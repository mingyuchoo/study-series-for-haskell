{-# LANGUAGE OverloadedStrings #-}

module Main (
  main,
) where

import Data.Maybe (fromMaybe)
import Network.Wai.Handler.Warp (defaultSettings, runSettings, setHost, setPort)
import System.Environment (lookupEnv)
import System.IO (hSetEncoding, stderr, stdout, utf8)
import Text.Read (readMaybe)
import Todo.Api.Server (application)
import Todo.Store.Sqlite (openStore)

defaultPort :: Int
defaultPort = 8080

defaultDatabasePath :: FilePath
defaultDatabasePath = "todo.db"

main :: IO ()
main = do
  hSetEncoding stdout utf8
  hSetEncoding stderr utf8
  path <- fromMaybe defaultDatabasePath <$> lookupEnv "TODO_DB"
  rawPort <- lookupEnv "TODO_API_PORT"
  let port = fromMaybe defaultPort (rawPort >>= readMaybe)
      settings = setHost "127.0.0.1" (setPort port defaultSettings)
  conn <- openStore path
  putStrLn ("api listening on 127.0.0.1:" <> show port <> " using " <> path)
  runSettings settings (application conn)
