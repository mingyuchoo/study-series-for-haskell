module WorkspaceTest
  ( tests
  ) where

import Application.Contexts.ChangeDirectory qualified as ChangeDirectory
import Application.Contexts.KeepHistory qualified as KeepHistory
import Application.Contexts.RunCommand qualified as RunCommand
import Application.Roles.Chronicle (Chronicle (Chronicle))
import Application.Roles.Chronicle qualified as Chronicle
import Application.Roles.Navigator (Navigator (Navigator))
import Application.Roles.Navigator qualified as Navigator
import Application.Roles.Shell (Shell (Shell))
import Application.Roles.Shell qualified as Shell
import Data.Functor.Identity (Identity (Identity), runIdentity)
import Data.IORef (modifyIORef, newIORef, readIORef)
import Data.Text (Text)
import Kernel.Error qualified as Error
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertEqual, testCase)

chronicle :: Chronicle Identity
chronicle =
  Chronicle
    { append = \_ _ -> Identity (Left Error.TimedOut)
    , recent = Identity (Right ["newer", "older"])
    }

navigator :: Navigator Identity
navigator =
  Navigator
    { resolve = Identity . Right . ("/work/" <>)
    , subdirectories = \partial -> Identity [partial <> "a", partial <> "b"]
    }

tests :: [TestTree]
tests =
  [ testCase "history is only read and written while it is kept" $ do
      let kept = KeepHistory.Kept
          forgotten = KeepHistory.Forgotten
          recorded keeping = runIdentity (KeepHistory.record keeping chronicle Nothing "hello")
          recalled keeping = runIdentity (KeepHistory.recall keeping chronicle)
      assertEqual "written" (Left Error.TimedOut) (recorded kept)
      assertEqual "not written" (Right ()) (recorded forgotten)
      assertEqual "read" (Right (Just ["newer", "older"])) (recalled kept)
      assertEqual "not read" (Right Nothing) (recalled forgotten)
  , testCase "a command is handed to the shell with its output" $ do
      printed <- newIORef ([] :: [Text])
      asked <- newIORef ([] :: [Text])
      let shell =
            Shell
              { run = \command emit -> do
                  modifyIORef asked (command :)
                  emit "one"
                  emit "two"
                  pure (Right 3)
              , interact = pure (Right 0)
              }
      ended <- RunCommand.run shell (\line -> modifyIORef printed (line :)) "make test"
      blank <- RunCommand.run shell (\line -> modifyIORef printed (line :)) "   "
      opened <- RunCommand.open shell
      commands <- readIORef asked
      output <- readIORef printed
      assertEqual "exit status" (Right 3) ended
      assertEqual "output in order" ["one", "two"] (reverse output)
      assertEqual
        "a blank command is refused"
        (Left (Error.InvalidInput "There is no command to run"))
        blank
      assertEqual "and never reaches the shell" ["make test"] commands
      assertEqual "the interactive shell" (Right 0) opened
  , testCase "directories are resolved and completed by the navigator" $ do
      assertEqual
        "resolved"
        (Right "/work/src")
        (runIdentity (ChangeDirectory.resolve navigator "src"))
      assertEqual
        "completed"
        ["sra", "srb"]
        (runIdentity (ChangeDirectory.complete navigator "sr"))
  ]
