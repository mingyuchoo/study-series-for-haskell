module Presentation.Highlight
  ( Mode (..)
  , Style (..)
  , Span (..)
  , Alignment (..)
  , TableRow (..)
  , Table (..)
  , Block (..)
  , maxHighlightBytes
  , maxTableRows
  , combine
  , urlOf
  , spans
  , merge
  , prefixBlock
  , bulletGlyph
  , isWordCharacter
  , startsUrl
  , bareUrl
  , angleUrl
  , limited
  , bullet
  , plainRun
  ) where

import Control.Monad (guard)
import Data.Char (isAlphaNum, isDigit, isSpace)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Unsafe (lengthWord8)

data Mode
  = Rendered
  | Raw
  deriving stock (Eq, Show)

data Style
  = Plain
  | Heading
  | Heading1
  | Heading2
  | Heading3
  | Marker
  | Code
  | CodeBlock
  | CodeLang
  | Strong
  | Emphasis
  | Underline
  | Strike
  | Quote
  | Bullet
  | CheckDone
  | CheckPartial
  | Link
  | Url
  | Rule
  | Meta
  | Comment
  | Todo
  | Done
  | TableHeader
  | TableBorder
  | LinkTo Text Style
  | Combined Style Style
  deriving stock (Eq, Show)

data Span = Span
  { style :: Style
  , text :: Text
  }
  deriving stock (Eq, Show)

data Alignment
  = AlignLeft
  | AlignCenter
  | AlignRight
  deriving stock (Eq, Show)

data TableRow
  = HeaderRow [[Span]]
  | BodyRow [[Span]]
  | DividerRow
  deriving stock (Eq, Show)

data Table = Table
  { alignments :: [Alignment]
  , rows :: [TableRow]
  }
  deriving stock (Eq, Show)

data Block
  = Wrapped
      { firstPrefix :: [Span]
      , nextPrefix :: [Span]
      , content :: [Span]
      }
  | RuleLine
      { prefix :: [Span]
      , style :: Style
      }
  | FenceOpen
      { prefix :: [Span]
      , label :: Text
      }
  | CodeLine
      { prefix :: [Span]
      , raw :: Text
      }
  | FenceClose
      { prefix :: [Span]
      }
  | TableBlock Table
  | Omit
  deriving stock (Eq, Show)

maxHighlightBytes :: Int
maxHighlightBytes = 4096

maxTableRows :: Int
maxTableRows = 256

combine :: Style -> Style -> Style
combine Plain second = second
combine first Plain = first
combine (LinkTo target first) second = LinkTo target (combine first second)
combine first (LinkTo target second) = LinkTo target (combine first second)
combine first second
  | first == second = first
  | otherwise = Combined first second

urlOf :: Style -> Maybe Text
urlOf = \case
  LinkTo target _ -> Just target
  Combined base overlay -> case urlOf overlay of
    Just target -> Just target
    Nothing -> urlOf base
  _ -> Nothing

prefixBlock :: [Span] -> Block -> Block
prefixBlock lead = \case
  Wrapped {firstPrefix, nextPrefix, content} ->
    Wrapped
      { firstPrefix = merge (lead <> firstPrefix)
      , nextPrefix = merge (lead <> nextPrefix)
      , content
      }
  RuleLine {prefix, style} -> RuleLine {prefix = merge (lead <> prefix), style}
  FenceOpen {prefix, label} -> FenceOpen {prefix = merge (lead <> prefix), label}
  CodeLine {prefix, raw} -> CodeLine {prefix = merge (lead <> prefix), raw}
  FenceClose {prefix} -> FenceClose {prefix = merge (lead <> prefix)}
  other -> other

bulletGlyph :: Int -> Text
bulletGlyph indent
  | indent >= 4 = "▪"
  | indent >= 2 = "◦"
  | otherwise = "•"

spans :: Style -> Text -> [Span]
spans style text = [Span {style, text} | not (Text.null text)]

merge :: [Span] -> [Span]
merge = \case
  first : second : rest
    | first.style == second.style ->
        merge (Span {style = first.style, text = first.text <> second.text} : rest)
  first : rest -> first : merge rest
  [] -> []

isWordCharacter :: Maybe Char -> Bool
isWordCharacter = maybe False isAlphaNum

startsUrl :: Text -> Bool
startsUrl text = "http://" `Text.isPrefixOf` text || "https://" `Text.isPrefixOf` text

bareUrl :: Text -> (Text, Text)
bareUrl text = (url, Text.drop (Text.length url) text)
  where
    candidate = Text.takeWhile (not . isSpace) text
    trimmed = Text.dropWhileEnd (`elem` ['.', ',', ';', ':', '!', '?', '\'', '"']) candidate
    url
      | ")" `Text.isSuffixOf` trimmed && not (Text.any (== '(') trimmed) =
          Text.dropEnd 1 trimmed
      | otherwise = trimmed

angleUrl :: Text -> Maybe (Text, Text)
angleUrl text = case Text.break (== '>') (Text.drop 1 text) of
  (target, closing)
    | not (Text.null closing)
    , startsUrl target
    , not (Text.any isSpace target) ->
        Just ("<" <> target <> ">", Text.drop 1 closing)
  _ -> Nothing

limited
  :: (state -> Style)
  -> (state -> Text -> (state, [Span]))
  -> state
  -> Text
  -> (state, [Span])
limited baseStyle structured state line
  | lengthWord8 line > maxHighlightBytes = (state, spans (baseStyle state) line)
  | otherwise = structured state line

bullet :: (Text -> Char -> Bool) -> Text -> Maybe (Text, Text, Text)
bullet marks line = do
  let (indent, body) = Text.span (== ' ') line
      (digits, afterDigits) = Text.span isDigit body
      found
        | Text.null digits = do
            (character, rest) <- Text.uncons body
            guard (marks indent character)
            pure (Text.singleton character, rest)
        | otherwise = do
            guard (Text.length digits <= 9)
            (character, rest) <- Text.uncons afterDigits
            guard (character `elem` ['.', ')'])
            pure (digits <> Text.singleton character, rest)
  (marker, rest) <- found
  guard (maybe True (isSpace . fst) (Text.uncons rest))
  pure (indent, marker, rest)

plainRun :: (Char -> Bool) -> Text -> (Text, Text)
plainRun isSpecial text = (first <> more, after)
  where
    (first, remainder) = Text.splitAt 1 text
    (more, after) = Text.break isSpecial remainder
