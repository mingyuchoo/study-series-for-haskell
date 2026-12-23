-- | 표준 오류로 내보내는 작은 로거.
module Taskboard.Server.Log (Level (..), Logger, newLogger, silent, parseLevel, shown) where

import Control.Concurrent.MVar (newMVar, withMVar)
import Control.Monad (when)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.IO.Utf8 qualified as T
import Data.Time (getCurrentTime)
import Data.Time.Format.ISO8601 (iso8601Show)
import System.IO (stderr)

data Level = Debug | Info | Warn | Error
    deriving stock (Eq, Ord, Show)

type Logger = Level -> Text -> IO ()

newLogger :: Level -> IO Logger
newLogger threshold = do
    lock <- newMVar ()
    pure $ \level message -> when (level >= threshold) $ do
        now <- getCurrentTime
        withMVar lock $ \_ ->
            T.hPutStrLn stderr (T.unwords [T.pack (iso8601Show now), T.toUpper (shown level), message])

silent :: Logger
silent _ _ = pure ()

parseLevel :: String -> Maybe Level
parseLevel = \case
    "debug" -> Just Debug
    "info" -> Just Info
    "warn" -> Just Warn
    "error" -> Just Error
    _ -> Nothing

shown :: (Show a) => a -> Text
shown = T.pack . show
