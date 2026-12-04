module ShellTest (tests) where

import Data.IORef (modifyIORef', newIORef, readIORef)
import Data.Text (Text)
import Infrastructure.Shell qualified as Shell
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Support qualified
import System.Directory (canonicalizePath, createDirectoryIfMissing)
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertEqual, testCase)

workspace :: String -> IO FilePath
workspace name = do
  root <- Support.freshRoot name
  createDirectoryIfMissing True root
  canonicalizePath root

running :: FilePath -> Double -> Text -> IO (Either Error Int, [Text])
running directory seconds command = do
  seen <- newIORef []
  ended <- Shell.run directory seconds command (\line -> modifyIORef' seen (line :))
  printed <- readIORef seen
  pure (ended, reverse printed)

tests :: [TestTree]
tests =
  [ testCase "output is passed on line by line and the status is returned" $ do
      root <- workspace "shell-lines"
      (ended, printed) <- running root 10 "printf 'one\\ntwo\\n'; exit 3"
      assertEqual "status" (Right 3) ended
      assertEqual "lines" ["one", "two"] printed
  , testCase "the command is read by a shell and runs in the given directory" $ do
      root <- workspace "shell-cwd"
      writeFile (root <> "/marker") ""
      (ended, printed) <- running root 10 "ls | tr a-z A-Z && echo done 1>&2"
      assertEqual "status" (Right 0) ended
      assertEqual "lines" ["MARKER", "done"] printed
  , testCase "the command is asked for colour, which it may ignore" $ do
      root <- workspace "shell-colour"
      (ended, printed) <- running root 10 "echo $FORCE_COLOR-$CLICOLOR_FORCE"
      assertEqual "status" (Right 0) ended
      assertEqual "variables" ["1-1"] printed
  , testCase "a command that does not end is stopped" $ do
      root <- workspace "shell-slow"
      (ended, _) <- running root 0.3 "sleep 30"
      assertEqual "ending" (Left Error.TimedOut) ended
  , testCase "the interactive shell reports how it ended" $ do
      root <- workspace "shell-interactive"
      succeeded <- Shell.interactive "true" root
      failed <- Shell.interactive "false" root
      missing <- Shell.interactive "no-such-shell-for-the-agent" root
      assertEqual "success" (Right 0) succeeded
      assertEqual "failure" (Right 1) failed
      assertEqual "missing" True (either (const True) (const False) missing)
  ]
