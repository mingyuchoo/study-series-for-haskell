module Presentation.Markdown
  ( Style (..)
  , Span (..)
  , State
  , start
  , maxHighlightBytes
  , baseStyle
  , highlight
  ) where

import Control.Monad (guard)
import Data.Char (isAlphaNum, isDigit, isPunctuation, isSpace, isSymbol)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Unsafe (lengthWord8)

data Style
  = Plain
  | Heading
  | Marker
  | Code
  | CodeBlock
  | Strong
  | Emphasis
  | Quote
  | Bullet
  | Link
  | Url
  | Rule
  deriving stock (Eq, Show)

data Span = Span
  { style :: Style
  , text :: Text
  }
  deriving stock (Eq, Show)

data State
  = Prose
  | Fenced Char Int
  deriving stock (Eq, Show)

start :: State
start = Prose

maxHighlightBytes :: Int
maxHighlightBytes = 4096

baseStyle :: State -> Style
baseStyle = \case
  Prose -> Plain
  Fenced _ _ -> CodeBlock

highlight :: State -> Text -> (State, [Span])
highlight state line
  | lengthWord8 line > maxHighlightBytes = (state, spans (baseStyle state) line)
  | otherwise = structured state line

structured :: State -> Text -> (State, [Span])
structured state line = case state of
  Fenced fence size
    | Just (character, run, rest) <- fenceOf line
    , character == fence
    , run >= size
    , Text.all isSpace rest ->
        (Prose, spans Marker line)
    | otherwise -> (state, spans CodeBlock line)
  Prose -> case fenceOf line of
    Just (character, run, _) -> (Fenced character run, spans Marker line)
    Nothing -> (Prose, merge (block Plain line))

spans :: Style -> Text -> [Span]
spans style text = [Span {style, text} | not (Text.null text)]

indentOf :: Text -> Maybe (Text, Text)
indentOf line = do
  let (indent, body) = Text.span (== ' ') line
  guard (Text.length indent <= 3)
  pure (indent, body)

fenceOf :: Text -> Maybe (Char, Int, Text)
fenceOf line = do
  (_, body) <- indentOf line
  (character, _) <- Text.uncons body
  guard (character == '`' || character == '~')
  let (run, rest) = Text.span (== character) body
  guard (Text.length run >= 3)
  guard (character /= '`' || not (Text.any (== '`') rest))
  pure (character, Text.length run, rest)

isHeading :: Text -> Bool
isHeading line = case indentOf line of
  Just (_, body) ->
    let (hashes, rest) = Text.span (== '#') body
     in Text.length hashes `elem` [1 .. 6] && maybe True (isSpace . fst) (Text.uncons rest)
  Nothing -> False

isRule :: Text -> Bool
isRule line = case indentOf line of
  Just (_, body) -> case Text.uncons marks of
    Just (character, _) ->
      character `elem` ['-', '*', '_']
        && Text.all (== character) marks
        && Text.length marks >= 3
        && Text.all (`elem` [' ', '\t', character]) body
    Nothing -> False
    where
      marks = Text.filter (not . isSpace) body
  Nothing -> False

quoteOf :: Text -> Maybe (Text, Text)
quoteOf line = do
  (indent, body) <- indentOf line
  ('>', rest) <- Text.uncons body
  let (space, content) = Text.splitAt 1 rest
  if space == " "
    then pure (indent <> "> ", content)
    else pure (indent <> ">", rest)

bulletOf :: Text -> Maybe (Text, Text, Text)
bulletOf line = do
  let (indent, body) = Text.span (== ' ') line
      (digits, afterDigits) = Text.span isDigit body
  (marker, rest) <-
    if Text.null digits
      then do
        (character, rest) <- Text.uncons body
        guard (character `elem` ['-', '*', '+'])
        pure (Text.singleton character, rest)
      else do
        guard (Text.length digits <= 9)
        (character, rest) <- Text.uncons afterDigits
        guard (character `elem` ['.', ')'])
        pure (digits <> Text.singleton character, rest)
  guard (maybe True (isSpace . fst) (Text.uncons rest))
  pure (indent, marker, rest)

block :: Style -> Text -> [Span]
block base line
  | isHeading line = spans Heading line
  | isRule line = spans Rule line
  | Just (marker, rest) <- quoteOf line = spans Marker marker <> block Quote rest
  | Just (indent, marker, rest) <- bulletOf line =
      spans base indent <> spans Bullet marker <> inline base rest
  | otherwise = inline base line

merge :: [Span] -> [Span]
merge = \case
  first : second : rest
    | first.style == second.style ->
        merge (Span {style = first.style, text = first.text <> second.text} : rest)
  first : rest -> first : merge rest
  [] -> []

findRun :: Char -> Int -> Text -> Maybe (Text, Text)
findRun character size = search Text.empty
  where
    search seen text
      | Text.null from = Nothing
      | Text.length run == size = Just (seen <> before, after)
      | otherwise = search (seen <> before <> run) after
      where
        (before, from) = Text.break (== character) text
        (run, after) = Text.span (== character) from

isWordCharacter :: Maybe Char -> Bool
isWordCharacter = maybe False isAlphaNum

isSpecial :: Char -> Bool
isSpecial character = character `elem` ['\\', '`', '*', '_', '[', '!', '<', 'h']

inline :: Style -> Text -> [Span]
inline base = go Nothing
  where
    go previous text = case Text.uncons text of
      Nothing -> []
      Just (character, rest) -> case character of
        '\\'
          | Just (escaped, after) <- Text.uncons rest
          , isPunctuation escaped || isSymbol escaped ->
              Span base (Text.pack [character, escaped]) : go (Just escaped) after
        '`' -> code text
        '*' -> delimited previous '*' text
        '_' -> delimited previous '_' text
        '[' -> link Text.empty text
        '!' | "[" `Text.isPrefixOf` rest -> link "!" rest
        '<' -> autolink previous text
        'h'
          | not (isWordCharacter previous)
          , "http://" `Text.isPrefixOf` text || "https://" `Text.isPrefixOf` text ->
              bareUrl text
        _ -> plain previous text

    plain previous text = Span base run : go (lastOf previous run) after
      where
        (first, remainder) = Text.splitAt 1 text
        (more, after) = Text.break isSpecial remainder
        run = first <> more

    lastOf previous run = if Text.null run then previous else Just (Text.last run)

    literal previous text size =
      let (run, after) = Text.splitAt size text
       in Span base run : go (lastOf previous run) after

    code text = case findRun '`' size after of
      Just (content, rest) -> Span Code (ticks <> content <> ticks) : go (Just '`') rest
      Nothing -> Span base ticks : go (Just '`') after
      where
        (ticks, after) = Text.span (== '`') text
        size = Text.length ticks

    delimited previous delimiter text
      | size > 2 = literal previous text size
      | delimiter == '_' && isWordCharacter previous = literal previous text size
      | otherwise = case findRun delimiter size after of
          Just (content, rest)
            | valid content rest ->
                [Span Marker run, Span style content, Span Marker run]
                  <> go (Just delimiter) rest
          _ -> literal previous text size
      where
        (run, after) = Text.span (== delimiter) text
        size = Text.length run
        style = if size == 2 then Strong else Emphasis
        valid content rest =
          not (Text.null content)
            && not (isSpace (Text.head content))
            && not (isSpace (Text.last content))
            && (delimiter /= '_' || not (isWordCharacter (fst <$> Text.uncons rest)))

    link bang text = case Text.break (== ']') label of
      (inner, closing)
        | "](" `Text.isPrefixOf` closing
        , (target, after) <- Text.break (== ')') (Text.drop 2 closing)
        , not (Text.null after) ->
            Span Link (bang <> "[" <> inner <> "]")
              : Span Url ("(" <> target <> ")")
              : go (Just ')') (Text.drop 1 after)
      _ -> Span base (bang <> "[") : go (Just '[') label
      where
        label = Text.drop 1 text

    autolink previous text = case Text.break (== '>') (Text.drop 1 text) of
      (target, closing)
        | not (Text.null closing)
        , "http://" `Text.isPrefixOf` target || "https://" `Text.isPrefixOf` target
        , not (Text.any isSpace target) ->
            Span Url ("<" <> target <> ">") : go (Just '>') (Text.drop 1 closing)
      _ -> literal previous text 1

    bareUrl text = Span Url url : go (Just (Text.last url)) (Text.drop (Text.length url) text)
      where
        candidate = Text.takeWhile (not . isSpace) text
        trimmed = Text.dropWhileEnd (`elem` ['.', ',', ';', ':', '!', '?', '\'', '"']) candidate
        url =
          if ")" `Text.isSuffixOf` trimmed && not (Text.any (== '(') trimmed)
            then Text.dropEnd 1 trimmed
            else trimmed
