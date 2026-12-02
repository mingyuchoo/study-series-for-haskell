module Presentation.Highlight
  ( Style (..)
  , Span (..)
  , maxHighlightBytes
  , spans
  , merge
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

data Style
  = Plain
  | Heading
  | Marker
  | Code
  | CodeBlock
  | Strong
  | Emphasis
  | Underline
  | Strike
  | Quote
  | Bullet
  | Link
  | Url
  | Rule
  | Meta
  | Comment
  | Todo
  | Done
  deriving stock (Eq, Show)

data Span = Span
  { style :: Style
  , text :: Text
  }
  deriving stock (Eq, Show)

maxHighlightBytes :: Int
maxHighlightBytes = 4096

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
