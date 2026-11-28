{-# LANGUAGE GeneralizedNewtypeDeriving #-}

module Lib
    ( someFunc
    ) where

import           Control.Monad.Reader

data AppEnv = AppEnv
  { dbConnString :: String
  , logLevel     :: Int
  }

newtype App a = App {unApp :: ReaderT AppEnv IO a}
  deriving (Applicative, Functor, Monad, MonadIO, MonadReader AppEnv)

logMessage :: String -> App ()
logMessage msg = do
  env <- ask
  liftIO $ putStrLn $ "[Log Level " ++ show (logLevel env) ++ "] " ++ msg

getUser :: Int -> App String
getUser userId = do
  env <- ask
  liftIO $ putStrLn $ "Connecting to DB: " ++ dbConnString env
  return $ "User" ++ show userId

program :: App ()
program = do
  logMessage "Starting application..."
  user <- getUser 101
  logMessage $ "Fetched: " ++ user

someFunc :: IO ()
someFunc = do
  let env = AppEnv "postgres://localhost:5432" 1
  runReaderT (unApp program) env
