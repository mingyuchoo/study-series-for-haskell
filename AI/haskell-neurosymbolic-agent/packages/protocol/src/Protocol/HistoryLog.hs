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
import Data.List.NonEmpty qualified as NonEmpty
import Data.Maybe (mapMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Time.Clock.POSIX (posixSecondsToUTCTime)
import Data.Time.Format.ISO8601 (iso8601Show)

data Entry = Entry
  { time :: Text
  , session :: Maybe Text
  , cwd :: Text
  , text :: Text
  }
  deriving stock (Eq, Show)

maxRecalled :: Int
maxRecalled = 1000

timestamp :: Integer -> Text
timestamp = Text.pack . iso8601Show . posixSecondsToUTCTime . fromInteger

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

latest :: ByteString -> [Text]
latest =
  take maxRecalled
    . map NonEmpty.head
    . NonEmpty.group
    . reverse
    . mapMaybe textOf
    . Char8.lines
