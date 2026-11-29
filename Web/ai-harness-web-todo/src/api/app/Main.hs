{-# LANGUAGE OverloadedStrings #-}

module Main
  ( main
  ) where

import Data.Maybe (fromMaybe)
import Network.Wai.Handler.Warp (defaultSettings, runSettings, setHost, setPort)
import System.Environment (lookupEnv)
import Text.Read (readMaybe)
import Todo.Api.Server (application)
import Todo.Store.Sqlite (openStore)

defaultPort :: Int
defaultPort = 8080

defaultDatabasePath :: FilePath
defaultDatabasePath = "todo.db"

main :: IO ()
main = do
  path <- fromMaybe defaultDatabasePath <$> lookupEnv "TODO_DB"
  rawPort <- lookupEnv "TODO_API_PORT"
  let port = fromMaybe defaultPort (rawPort >>= readMaybe)
      settings = setHost "127.0.0.1" (setPort port defaultSettings)
  conn <- openStore path
  putStrLn ("api listening on 127.0.0.1:" <> show port <> " using " <> path)
  runSettings settings (application conn)
