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
  ) where

import Data.Char (isAlphaNum, isSpace)
import Data.Text (Text)
import Data.Text qualified as Text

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
    url =
      if ")" `Text.isSuffixOf` trimmed && not (Text.any (== '(') trimmed)
        then Text.dropEnd 1 trimmed
        else trimmed

angleUrl :: Text -> Maybe (Text, Text)
angleUrl text = case Text.break (== '>') (Text.drop 1 text) of
  (target, closing)
    | not (Text.null closing)
    , startsUrl target
    , not (Text.any isSpace target) ->
        Just ("<" <> target <> ">", Text.drop 1 closing)
  _ -> Nothing
