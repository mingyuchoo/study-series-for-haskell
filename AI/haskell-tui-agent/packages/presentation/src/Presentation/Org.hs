module Presentation.Org
  ( State
  , start
  , baseStyle
  , highlight
  ) where

import Control.Monad (guard)
import Data.Char (isAlphaNum, isDigit, isSpace)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Unsafe (lengthWord8)
import Presentation.Highlight
  ( Span (..)
  , Style (..)
  , angleUrl
  , bareUrl
  , isWordCharacter
  , maxHighlightBytes
  , merge
  , spans
  , startsUrl
  )

data State
  = Prose
  | Verbatim Text
  | Quoted Text
  deriving stock (Eq, Show)

start :: State
start = Prose

baseStyle :: State -> Style
baseStyle = \case
  Prose -> Plain
  Verbatim _ -> CodeBlock
  Quoted _ -> Quote

highlight :: State -> Text -> (State, [Span])
highlight state line
  | lengthWord8 line > maxHighlightBytes = (state, spans (baseStyle state) line)
  | otherwise = structured state line

structured :: State -> Text -> (State, [Span])
structured state line = case state of
  Verbatim name
    | ends name line -> (Prose, spans Marker line)
    | otherwise -> (state, spans CodeBlock line)
  Quoted name
    | ends name line -> (Prose, spans Marker line)
    | otherwise -> (state, merge (listed Quote line))
  Prose -> case directiveOf line of
    Just directive
      | Just name <- blockName "begin_" directive -> (opened name, spans Marker line)
      | "end_" `Text.isPrefixOf` directive -> (Prose, spans Marker line)
      | otherwise -> (Prose, spans Meta line)
    Nothing -> (Prose, merge (block line))

directiveOf :: Text -> Maybe Text
directiveOf line = Text.toLower <$> Text.stripPrefix "#+" (Text.stripStart line)

blockName :: Text -> Text -> Maybe Text
blockName prefix directive = do
  rest <- Text.stripPrefix prefix directive
  let name = Text.takeWhile (not . isSpace) rest
  guard (not (Text.null name))
  pure name

ends :: Text -> Text -> Bool
ends name line = (directiveOf line >>= blockName "end_") == Just name

opened :: Text -> State
opened name
  | name `elem` ["src", "example", "export", "comment"] = Verbatim name
  | name `elem` ["quote", "verse"] = Quoted name
  | otherwise = Prose

headingOf :: Text -> Maybe (Text, Text)
headingOf line = do
  let (stars, rest) = Text.span (== '*') line
  guard (not (Text.null stars))
  (' ', text) <- Text.uncons rest
  pure (stars <> " ", text)

title :: Text -> [Span]
title text = case keyword of
  "TODO" | bounded -> Span Todo keyword : spans Heading rest
  "DONE" | bounded -> Span Done keyword : spans Heading rest
  _ -> spans Heading text
  where
    (keyword, rest) = Text.splitAt 4 text
    bounded = maybe True (isSpace . fst) (Text.uncons rest)

isComment :: Text -> Bool
isComment line = body == "#" || "# " `Text.isPrefixOf` body
  where
    body = Text.stripStart line

isRule :: Text -> Bool
isRule line = Text.length body >= 5 && Text.all (== '-') body
  where
    body = Text.strip line

isFixedWidth :: Text -> Bool
isFixedWidth line = body == ":" || ": " `Text.isPrefixOf` body
  where
    body = Text.stripStart line

isDrawer :: Text -> Bool
isDrawer line = case Text.stripPrefix ":" (Text.strip line) >>= Text.stripSuffix ":" of
  Just name -> not (Text.null name) && Text.all isNameCharacter name
  Nothing -> False
  where
    isNameCharacter character = isAlphaNum character || character == '_' || character == '-'

checkboxes :: [Text]
checkboxes = [" [ ]", " [X]", " [x]", " [-]"]

bulletOf :: Text -> Maybe (Text, Text, Text)
bulletOf line = do
  let (indent, body) = Text.span (== ' ') line
      (digits, afterDigits) = Text.span isDigit body
  (marker, rest) <-
    if Text.null digits
      then do
        (character, rest) <- Text.uncons body
        guard (character `elem` ['-', '+'] || (character == '*' && not (Text.null indent)))
        pure (Text.singleton character, rest)
      else do
        guard (Text.length digits <= 9)
        (character, rest) <- Text.uncons afterDigits
        guard (character `elem` ['.', ')'])
        pure (digits <> Text.singleton character, rest)
  guard (maybe True (isSpace . fst) (Text.uncons rest))
  let (box, afterBox) = Text.splitAt 4 rest
  if box `elem` checkboxes && maybe True (isSpace . fst) (Text.uncons afterBox)
    then pure (indent, marker <> box, afterBox)
    else pure (indent, marker, rest)

block :: Text -> [Span]
block line
  | Just (stars, rest) <- headingOf line = spans Heading stars <> title rest
  | isComment line = spans Comment line
  | isRule line = spans Rule line
  | isFixedWidth line = spans Code line
  | isDrawer line = spans Meta line
  | otherwise = listed Plain line

listed :: Style -> Text -> [Span]
listed base line = case bulletOf line of
  Just (indent, marker, rest) -> spans base indent <> spans Bullet marker <> inline base rest
  Nothing -> inline base line

emphasisOf :: Char -> Maybe Style
emphasisOf = \case
  '*' -> Just Strong
  '/' -> Just Emphasis
  '_' -> Just Underline
  '+' -> Just Strike
  '=' -> Just Code
  '~' -> Just Code
  _ -> Nothing

opens :: Maybe Char -> Bool
opens =
  maybe
    True
    (\character -> isSpace character || character `elem` ['-', '(', '\'', '"', '{'])

closes :: Text -> Bool
closes after = case Text.uncons after of
  Nothing -> True
  Just (character, _) ->
    isSpace character
      || character `elem` ['-', '.', ',', ';', ':', '!', '?', '\'', ')', '}', '[', '"', '\\']

closing :: Char -> Text -> Maybe (Text, Text)
closing marker rest = do
  (first, _) <- Text.uncons rest
  guard (not (isSpace first))
  search 0 rest
  where
    search seen text = do
      let (before, from) = Text.break (== marker) text
          size = seen + Text.length before
          after = Text.drop 1 from
          endsWell
            | Text.null before = seen > 0
            | otherwise = not (isSpace (Text.last before))
      guard (not (Text.null from))
      if endsWell && closes after
        then pure (Text.take size rest, after)
        else search (size + 1) after

linkOf :: Text -> Maybe ([Span], Text)
linkOf text = do
  body <- Text.stripPrefix "[[" text
  let (target, closingPart) = Text.break (== ']') body
  guard (not (Text.null target))
  case Text.stripPrefix "]]" closingPart of
    Just after -> pure ([Span Marker "[[", Span Url target, Span Marker "]]"], after)
    Nothing -> do
      described <- Text.stripPrefix "][" closingPart
      let (label, end) = Text.breakOn "]]" described
      guard (not (Text.null label) && not (Text.null end))
      pure
        ( [Span Marker "[[", Span Url target, Span Marker "][", Span Link label, Span Marker "]]"]
        , Text.drop 2 end
        )

isSpecial :: Char -> Bool
isSpecial character = character `elem` ['*', '/', '_', '+', '=', '~', '[', '<', 'h']

inline :: Style -> Text -> [Span]
inline base = go Nothing
  where
    go previous text = case Text.uncons text of
      Nothing -> []
      Just (character, rest)
        | Just style <- emphasisOf character
        , opens previous
        , Just (content, after) <- closing character rest ->
            emphasized style (Text.singleton character) content <> go (Just character) after
        | character == '['
        , Just (found, after) <- linkOf text ->
            found <> go (Just ']') after
        | character == '<'
        , Just (url, after) <- angleUrl text ->
            Span Url url : go (Just '>') after
        | character == 'h'
        , not (isWordCharacter previous)
        , startsUrl text ->
            let (url, after) = bareUrl text
             in Span Url url : go (Just (Text.last url)) after
        | otherwise -> plain text

    emphasized style marker content = case style of
      Code -> [Span Code (marker <> content <> marker)]
      _ -> [Span Marker marker, Span style content, Span Marker marker]

    plain text = Span base run : go (Just (Text.last run)) after
      where
        (first, remainder) = Text.splitAt 1 text
        (more, after) = Text.break isSpecial remainder
        run = first <> more
