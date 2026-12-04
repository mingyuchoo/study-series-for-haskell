module ProfileTest (tests) where

import Control.Concurrent (newEmptyMVar, putMVar, takeMVar, threadDelay)
import Control.Concurrent.Async (mapConcurrently, replicateConcurrently, wait, withAsync)
import Control.Monad (when)
import Data.IORef (modifyIORef', newIORef, readIORef)
import Data.Text (Text)
import Data.Text qualified as Text
import Infrastructure.LineChannel qualified as LineChannel
import Infrastructure.Profile (Profile)
import Infrastructure.Profile qualified as Profile
import Infrastructure.Scope (Scope)
import Infrastructure.Scope qualified as Scope
import Kernel.Error qualified as Error
import Kernel.Provider qualified as Provider
import PlatformSupport qualified
import Protocol.JsonLine qualified as JsonLine
import Support qualified
import System.Directory (createDirectoryIfMissing, doesPathExist)
import System.FilePath (isRelative, takeFileName, (</>))
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertEqual, assertFailure, testCase)

lockPath :: Profile -> Text
lockPath profile = Text.pack (Profile.home profile </> ".operation.lock")

holdLock :: Scope -> Profile -> IO ()
holdLock scope profile = do
  holder <- Support.spawn scope profile ["hold-lock", lockPath profile]
  channel <- LineChannel.start scope JsonLine.maxBytes (const False) holder
  announced <- LineChannel.next channel
  case announced of
    LineChannel.Line LineChannel.Stdout "locked" -> pure ()
    _ -> assertFailure "lock holder did not start"

tests :: [TestTree]
tests =
  [ testCase "home is private and per provider" $ do
      profile <- Support.profile "private"
      let home = Profile.home profile
      private <- PlatformSupport.hasMode 0o700 home
      assertEqual "name" "claude" (takeFileName home)
      assertBool "absolute" (not (isRelative home))
      assertBool "permissions" private
  , testCase "a symbolic link is not accepted as a profile" $ do
      root <- Support.freshRoot "linked"
      elsewhere <- Support.freshRoot "linked-target"
      createDirectoryIfMissing True root
      createDirectoryIfMissing True elsewhere
      linked <- PlatformSupport.linkDirectory elsewhere (root </> "claude")
      when linked $ do
        prepared <- Profile.prepare root Provider.Claude
        case prepared of
          Left (Error.ProfileUnavailable _) -> pure ()
          Left failure -> assertFailure (Text.unpack (Error.toMessage failure))
          Right _ -> assertFailure "a linked profile was accepted"
  , testCase "a symbolic link is not accepted as a lock file" $ do
      profile <- Support.profile "linked-lock"
      target <- Support.freshRoot "linked-lock-target"
      linked <- PlatformSupport.linkFile target (Profile.home profile </> ".operation.lock")
      when linked $ do
        result <- Profile.withLock profile (pure (Right ()))
        exists <- doesPathExist target
        assertBool "refused" (either (const True) (const False) result)
        assertBool "nothing was created through the link" (not exists)
  , testCase "providers prepared at once share a new root" $ do
      root <- Support.freshRoot "concurrent"
      results <- replicateConcurrently 8 (mapConcurrently (Profile.prepare root) Provider.all)
      assertEqual
        "failures"
        []
        [Error.toMessage failure | Left failure <- concat results]
  , testCase "unlocked profile runs operation" $ do
      profile <- Support.profile "free"
      result <- Profile.withLock profile (pure (Right ("ran" :: Text)))
      assertEqual "result" "ran" (Support.ok result)
  , testCase "held profile is busy" $ do
      profile <- Support.profile "busy"
      result <- Scope.with $ \scope -> do
        holdLock scope profile
        Profile.withLock profile (pure (Right ()))
      Support.checkError "busy" Error.ProfileBusy result
  , testCase "waiting operation runs after release" $ do
      profile <- Support.profile "waiting"
      waits <- newIORef (0 :: Int)
      held <- newEmptyMVar
      let holder = Scope.with $ \scope -> do
            holdLock scope profile
            putMVar held ()
            threadDelay 50000
      result <- withAsync holder $ \holding -> do
        takeMVar held
        outcome <-
          Profile.withLockWaiting (modifyIORef' waits (+ 1)) profile (pure (Right ("ran" :: Text)))
        wait holding
        pure outcome
      announced <- readIORef waits
      assertEqual "result" "ran" (Support.ok result)
      assertEqual "announced once" 1 announced
  ]
