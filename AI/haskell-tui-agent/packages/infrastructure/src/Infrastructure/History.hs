module Infrastructure.History
  ( Entry (..)
  , SessionInfo (..)
  , fileName
  , sessionsFileName
  , path
  , sessionsPath
  , maxRecalled
  , maxSessions
  , maxTailBytes
  , timestamp
  , encode
  , append
  , recordSession
  , recent
  , recentSessions
  ) where

import Control.Exception (IOException, try)
import Data.Aeson ((.:), (.:?), (.=))
import Data.Aeson qualified as Aeson
import Data.Aeson.Encoding qualified as Encoding
import Data.Aeson.Types (parseMaybe)
import Data.Bifunctor (first)
import Data.ByteString (ByteString)
import Data.ByteString qualified as ByteString
import Data.ByteString.Char8 qualified as Char8
import Data.ByteString.Lazy qualified as Lazy
import Data.Char (isControl)
import Data.List (sortOn)
import Data.Maybe (fromMaybe, mapMaybe)
import Data.Ord (Down (Down))
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Time.Clock.POSIX (getPOSIXTime)
import Infrastructure.Platform qualified as Platform
import Infrastructure.Profile (Profile)
import Infrastructure.Profile qualified as Profile
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import System.Directory (doesFileExist)
import System.FilePath ((</>))
import System.IO
  ( IOMode (ReadMode)
  , SeekMode (AbsoluteSeek)
  , hFileSize
  , hSeek
  , withBinaryFile
  )

data Entry = Entry
  { time :: Text
  , session :: Maybe Text
  , cwd :: Text
  , text :: Text
  }
  deriving stock (Eq, Show)

data SessionInfo = SessionInfo
  { id :: Text
  , time :: Text
  , cwd :: Text
  , preview :: Text
  }
  deriving stock (Eq, Show)

fileName :: FilePath
fileName = "history.jsonl"

sessionsFileName :: FilePath
sessionsFileName = "sessions.jsonl"

path :: Profile -> FilePath
path profile = Profile.home profile </> fileName

sessionsPath :: Profile -> FilePath
sessionsPath profile = Profile.home profile </> sessionsFileName

maxRecalled :: Int
maxRecalled = 1000

maxSessions :: Int
maxSessions = 20

maxTailBytes :: Integer
maxTailBytes = 4 * 1024 * 1024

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

unavailable :: FilePath -> IOException -> Error
unavailable location failure =
  Error.ProfileUnavailable
    ("could not use " <> Text.pack location <> ": " <> Text.pack (show failure))

appendTo :: FilePath -> FilePath -> Maybe Text -> Text -> IO (Either Error ())
appendTo location directory session text = do
  seconds <- truncate <$> getPOSIXTime
  let entry = Entry {time = timestamp seconds, session, cwd = Text.pack directory, text}
  first (unavailable location)
    <$> try (Platform.appendPrivateFile location (encode entry <> "\n"))

append :: Profile -> FilePath -> Maybe Text -> Text -> IO (Either Error ())
append profile = appendTo (path profile)

recordSession :: Profile -> FilePath -> Text -> Text -> IO (Either Error ())
recordSession profile directory sessionId =
  appendTo (sessionsPath profile) directory (Just sessionId)

readTail :: FilePath -> IO ByteString
readTail location =
  withBinaryFile location ReadMode $ \handle -> do
    size <- hFileSize handle
    let offset = max 0 (size - maxTailBytes)
    hSeek handle AbsoluteSeek offset
    bytes <- ByteString.hGetContents handle
    let kept
          | offset > 0 = ByteString.drop 1 (Char8.dropWhile (/= '\n') bytes)
          | otherwise = bytes
    pure kept

readFileEntries :: FilePath -> IO (Either Error [ByteString])
readFileEntries location = doesFileExist location >>= load
  where
    load exists
      | not exists = pure (Right [])
      | otherwise = first (unavailable location) . fmap Char8.lines <$> try (readTail location)

flatten :: Text -> Text
flatten = Text.strip . Text.map blank
  where
    blank character
      | isControl character = ' '
      | otherwise = character

textOf :: ByteString -> Maybe Text
textOf line = do
  value <- Aeson.decodeStrict line
  found <- parseMaybe (Aeson.withObject "entry" (.: "text")) value
  kept (flatten found)
  where
    kept flattened
      | Text.null flattened = Nothing
      | otherwise = Just flattened

entryOf :: ByteString -> Maybe Entry
entryOf line = do
  value <- Aeson.decodeStrict line
  parseMaybe parseObject value
  where
    parseObject = Aeson.withObject "entry" $ \object -> do
      text <- object .: "text"
      session <- object .:? "session"
      time <- fromMaybe Text.empty <$> object .:? "time"
      cwd <- fromMaybe Text.empty <$> object .:? "cwd"
      pure Entry {time, session, cwd, text}

distinct :: [Text] -> [Text]
distinct = \case
  first_ : second : rest
    | first_ == second -> distinct (second : rest)
    | otherwise -> first_ : distinct (second : rest)
  short -> short

latest :: [ByteString] -> [Text]
latest = take maxRecalled . distinct . reverse . mapMaybe textOf

recent :: Profile -> IO (Either Error [Text])
recent profile = fmap latest <$> readFileEntries (path profile)

collectSessions :: [Entry] -> [SessionInfo]
collectSessions entries =
  go [] (map snd (sortOn (\(index, entry) -> (Down entry.time, Down index)) indexed))
  where
    indexed = zip [0 :: Int ..] entries
    go seen = \case
      [] -> []
      _ | length seen >= maxSessions -> []
      entry : rest -> case entry.session of
        Just sid
          | not (Text.null sid)
          , sid `notElem` seen ->
              SessionInfo
                { id = sid
                , time = entry.time
                , cwd = entry.cwd
                , preview = flatten entry.text
                }
                : go (sid : seen) rest
        _ -> go seen rest

recentSessions :: Profile -> IO (Either Error [SessionInfo])
recentSessions profile = do
  fromHistory <- readFileEntries (path profile)
  fromSessions <- readFileEntries (sessionsPath profile)
  pure $ do
    historyLines <- fromHistory
    sessionLines <- fromSessions
    Right (collectSessions (mapMaybe entryOf (historyLines <> sessionLines)))
