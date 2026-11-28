{-# LANGUAGE FlexibleInstances #-}

module Lib
    ( someFunc
    ) where

import           Control.Monad.IO.Class (MonadIO, liftIO)

class (Monad m) => MonadLogger m where
  logMsg :: String -> m ()

class (Monad m) => MonadDB m where
  fetchUser :: Int -> m String

program :: (MonadLogger m, MonadDB m) => m ()
program = do
  logMsg "Starting Tagless Final app..."
  user <- fetchUser 42
  logMsg $ "User found: " ++ user

newtype ProductionM a = ProductionM { runProd :: IO a }
     deriving (Applicative, Functor, Monad, MonadIO)

instance MonadLogger ProductionM where
  logMsg msg = liftIO $ putStrLn $ "[PROD LOG] " ++ msg

instance MonadDB ProductionM where
  fetchUser uid = liftIO $ return $ "User#" ++ show uid

instance MonadLogger (Either String) where
  logMsg _ = Right ()

instance MonadDB (Either String) where
  fetchUser 0   = Left "User not found"
  fetchUser uid = Right $ "TestUser" ++ show uid

someFunc :: IO ()
someFunc = runProd program
