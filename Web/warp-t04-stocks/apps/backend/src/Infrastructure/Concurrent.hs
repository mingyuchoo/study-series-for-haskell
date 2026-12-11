module Infrastructure.Concurrent
  ( trySync
  ) where

import Control.Exception (SomeAsyncException, SomeException, fromException, throwIO, try)

trySync :: IO a -> IO (Either SomeException a)
trySync action = do
  outcome <- try action
  case outcome of
    Left err | isAsync err -> throwIO err
    other -> pure other
  where
    isAsync err = case fromException err :: Maybe SomeAsyncException of
      Just _ -> True
      Nothing -> False
