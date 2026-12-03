module Protocol.HistoryLog
  ( Entry (..)
  , maxRecalled
  , timestamp
  , encode
  , latest
  ) where

import Data.Aeson ((.:), (.=))
import Data.Aeson qualified as Aeson
import Data.Aeson.Encoding qualified as Encoding
import Data.Aeson.Types (parseMaybe)
import Data.ByteString (ByteString)
import Data.ByteString.Char8 qualified as Char8
import Data.ByteString.Lazy qualified as Lazy
import Data.Char (isControl)
import Data.Maybe (mapMaybe)
import Data.Text (Text)
import Data.Text qualified as Text

data Entry = Entry
  { time :: Text
  , session :: Maybe Text
  , cwd :: Text
  , text :: Text
  }
  deriving stock (Eq, Show)

maxRecalled :: Int
maxRecalled = 1000

padded :: Int -> Integer -> Text
padded width number = Text.justifyRight width '0' (Text.pack (show number))

timestamp :: Integer -> Text
timestamp seconds =
  Text.intercalate "-" [padded 4 year, padded 2 month, padded 2 day]
    <> "T"
    <> Text.intercalate ":" [padded 2 hour, padded 2 minute, padded 2 second]
    <> "Z"
  where
    (days, secondOfDay) = seconds `divMod` 86400
    (hour, afterHour) = secondOfDay `divMod` 3600
    (minute, second) = afterHour `divMod` 60
    (era, dayOfEra) = (days + 719468) `divMod` 146097
    yearOfEra =
      (dayOfEra - dayOfEra `div` 1460 + dayOfEra `div` 36524 - dayOfEra `div` 146096) `div` 365
    dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra `div` 4 - yearOfEra `div` 100)
    shifted = (5 * dayOfYear + 2) `div` 153
    day = dayOfYear - (153 * shifted + 2) `div` 5 + 1
    month
      | shifted < 10 = shifted + 3
      | otherwise = shifted - 9
    carry
      | month <= 2 = 1
      | otherwise = 0
    year = yearOfEra + era * 400 + carry

encode :: Entry -> ByteString
encode entry =
  Lazy.toStrict . Encoding.encodingToLazyByteString . Aeson.pairs $
    "time" .= entry.time
      <> "session" .= entry.session
      <> "cwd" .= entry.cwd
      <> "text" .= entry.text

textOf :: ByteString -> Maybe Text
textOf line = do
  value <- Aeson.decodeStrict line
  found <- parseMaybe (Aeson.withObject "entry" (.: "text")) value
  kept (Text.strip (Text.map blank found))
  where
    blank character
      | isControl character = ' '
      | otherwise = character
    kept flattened
      | Text.null flattened = Nothing
      | otherwise = Just flattened

distinct :: [Text] -> [Text]
distinct = \case
  first_ : second : rest
    | first_ == second -> distinct (second : rest)
    | otherwise -> first_ : distinct (second : rest)
  short -> short

latest :: ByteString -> [Text]
latest = take maxRecalled . distinct . reverse . mapMaybe textOf . Char8.lines
