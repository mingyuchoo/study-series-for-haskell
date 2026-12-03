module Reasoning.Library
  ( Library
  , admit
  , parse
  , toText
  , maxLibraries
  ) where

import Data.Char (isAscii, isAsciiLower, isAsciiUpper, isDigit)
import Data.List (nub)
import Data.Text (Text)
import Data.Text qualified as Text

newtype Library = Library Text
  deriving stock (Eq, Show)

maxLibraries :: Int
maxLibraries = 16

isLetter :: Char -> Bool
isLetter character = isAsciiUpper character || isAsciiLower character || character == '_'

isComponent :: Text -> Bool
isComponent part = case Text.uncons part of
  Just (initial, rest) ->
    isLetter initial && Text.all (\character -> isLetter character || isDigit character) rest
  Nothing -> False

admit :: Text -> Either Text Library
admit name
  | Text.all isAscii name && all isComponent (Text.splitOn "." name) = Right (Library name)
  | otherwise = Left ("`" <> name <> "` is not a Lean module name.")

separator :: Char -> Bool
separator character = character == ',' || character == ' '

parse :: Text -> Either Text [Library]
parse text
  | length names > maxLibraries =
      Left ("At most " <> Text.pack (show maxLibraries) <> " modules can be imported.")
  | otherwise = traverse admit names
  where
    names = nub (filter (not . Text.null) (Text.split separator text))

toText :: Library -> Text
toText (Library name) = name
