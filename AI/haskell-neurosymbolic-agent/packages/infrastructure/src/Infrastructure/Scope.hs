module Infrastructure.Scope
  ( Scope
  , with
  , onRelease
  , async
  , fork
  ) where

import Control.Concurrent.Async (Async)
import Control.Concurrent.Async qualified as Async
import Control.Exception
  ( SomeAsyncException
  , SomeException
  , bracket
  , catch
  , fromException
  , mask_
  , throwIO
  )
import Control.Monad (void)
import Data.Foldable (traverse_)
import Data.IORef (IORef, atomicModifyIORef', newIORef)

newtype Scope = Scope (IORef [IO ()])

with :: (Scope -> IO a) -> IO a
with = bracket (Scope <$> newIORef []) release

release :: Scope -> IO ()
release (Scope finalizers) = do
  pending <- atomicModifyIORef' finalizers ([],)
  traverse_ quietly pending

quietly :: IO () -> IO ()
quietly action = action `catch` ignoreSynchronous

ignoreSynchronous :: SomeException -> IO ()
ignoreSynchronous failure = case fromException failure of
  Just (interruption :: SomeAsyncException) -> throwIO interruption
  Nothing -> pure ()

onRelease :: Scope -> IO () -> IO ()
onRelease (Scope finalizers) action =
  atomicModifyIORef' finalizers (\pending -> (action : pending, ()))

async :: Scope -> IO a -> IO (Async a)
async scope action = mask_ $ do
  job <- Async.asyncWithUnmask (\unmask -> unmask action)
  onRelease scope (Async.cancel job)
  pure job

fork :: Scope -> IO () -> IO ()
fork scope = void . async scope
