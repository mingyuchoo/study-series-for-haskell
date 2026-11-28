module Lib
    ( someFunc
    ) where

import           Control.Concurrent.STM.TVar (modifyTVar, modifyTVar', newTVar,
                                              readTVar, writeTVar)
import           Control.Monad.STM           (atomically)

import           Data.Foldable               (for_)
import           Data.Kind                   (Type)

someFunc :: IO ()
someFunc = do
  x <- atomically $ newTVar (3 :: Int)

  y <- atomically $ readTVar x
  print y

  atomically $ writeTVar x 7
  y <- atomically $ readTVar x
  print y

  atomically $ modifyTVar' x (* 2)
  y <- atomically $ readTVar x
  print y

  for_ [1 .. 10] $ \_ -> atomically $ modifyTVar' x (+ 1)
  y <- atomically $ readTVar x
  print y
