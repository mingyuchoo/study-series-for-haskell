module Infrastructure.History
  ( fileName
  , path
  , maxTailBytes
  , make
  , append
  , recent
  ) where

import Application.Roles.Chronicle (Chronicle (Chronicle))
import Application.Roles.Chronicle qualified as Chronicle
import Control.Exception (IOException, bracket, try)
import Data.Bifunctor (first)
import Data.ByteString (ByteString)
import Data.ByteString qualified as ByteString
import Data.ByteString.Char8 qualified as Char8
import Data.Text (Text)
import Data.Text qualified as Text
import Infrastructure.Profile (Profile)
import Infrastructure.Profile qualified as Profile
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Kernel.Provider (Provider)
import Protocol.HistoryLog (Entry (Entry))
import Protocol.HistoryLog qualified as HistoryLog
import System.Directory (doesFileExist)
import System.FilePath ((</>))
import System.IO
  ( BufferMode (NoBuffering)
  , IOMode (ReadMode)
  , SeekMode (AbsoluteSeek)
  , hClose
  , hFileSize
  , hSeek
  , hSetBuffering
  , withBinaryFile
  )
import System.Posix.IO qualified as Posix
import System.Posix.Time (epochTime)
import System.Posix.Types (FileMode)

fileName :: FilePath
fileName = "history.jsonl"

path :: Profile -> FilePath
path profile = Profile.home profile </> fileName

maxTailBytes :: Integer
maxTailBytes = 4 * 1024 * 1024

privatePermissions :: FileMode
privatePermissions = 0o600

make :: FilePath -> Provider -> FilePath -> Chronicle IO
make root provider directory =
  Chronicle
    { append = \session text -> prepared (\profile -> append profile directory session text)
    , recent = prepared recent
    }
  where
    prepared :: (Profile -> IO (Either Error a)) -> IO (Either Error a)
    prepared use = Profile.prepare root provider >>= either (pure . Left) use

unavailable :: FilePath -> IOException -> Error
unavailable location failure =
  Error.ProfileUnavailable
    ("could not use " <> Text.pack location <> ": " <> Text.pack (show failure))

write :: FilePath -> ByteString -> IO ()
write location bytes =
  bracket
    ( Posix.openFd
        location
        Posix.WriteOnly
        Posix.defaultFileFlags
          { Posix.append = True
          , Posix.creat = Just privatePermissions
          , Posix.cloexec = True
          , Posix.nofollow = True
          }
        >>= Posix.fdToHandle
    )
    hClose
    (\handle -> hSetBuffering handle NoBuffering >> ByteString.hPut handle bytes)

append :: Profile -> FilePath -> Maybe Text -> Text -> IO (Either Error ())
append profile directory session text = do
  seconds <- truncate . toRational <$> epochTime
  let entry = Entry {time = HistoryLog.timestamp seconds, session, cwd = Text.pack directory, text}
      location = path profile
  first (unavailable location) <$> try (write location (HistoryLog.encode entry <> "\n"))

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

recent :: Profile -> IO (Either Error [Text])
recent profile = doesFileExist location >>= load
  where
    location = path profile
    load exists
      | not exists = pure (Right [])
      | otherwise =
          first (unavailable location) . fmap HistoryLog.latest <$> try (readTail location)
