{-# LANGUAGE OverloadedStrings #-}

module Main (
  main,
) where

import Network.Wai.Handler.Warp (defaultSettings, runSettings, setHost, setPort)
import System.Environment (lookupEnv)
import System.IO (hSetEncoding, stderr, stdout, utf8)
import Todo.Store.Sqlite (openStore)
import Todo.Web.Config (WebConfig (..), resolveConfig)
import Todo.Web.Server (application)

main :: IO ()
main = do
  hSetEncoding stdout utf8
  hSetEncoding stderr utf8
  config <- resolveConfig <$> lookupEnv "TODO_DB" <*> lookupEnv "TODO_WEB_PORT"
  let
    settings = setHost "127.0.0.1" (setPort (webPort config) defaultSettings)
  conn <- openStore (webDatabasePath config)
  putStrLn
    ( "web listening on 127.0.0.1:"
        <> show (webPort config)
        <> " using "
        <> webDatabasePath config
    )
  runSettings settings (application conn)
