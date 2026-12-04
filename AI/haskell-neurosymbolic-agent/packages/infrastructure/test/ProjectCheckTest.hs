module ProjectCheckTest (tests) where

import Application.Roles.Checker qualified as Checker
import Data.Either (isLeft)
import Data.Text (Text)
import Data.Text qualified as Text
import Infrastructure.ProjectCheck qualified as ProjectCheck
import Kernel.Error (Error)
import Reasoning.ProjectCheck (Run)
import Reasoning.ProjectCheck qualified as Check
import Support qualified
import System.Directory
  ( createDirectoryIfMissing
  , doesFileExist
  , findExecutable
  , getHomeDirectory
  , removePathForcibly
  )
import System.Environment (setEnv)
import System.FilePath ((</>))
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertEqual, testCase)

runWith :: Maybe String -> FilePath -> Double -> Text -> IO (Either Error Run)
runWith sandbox cwd timeout text =
  (ProjectCheck.make ProjectCheck.Settings {cwd, timeout, sandbox}).run
    (either (error . show) id (Check.admit text))

run :: FilePath -> Double -> Text -> IO (Either Error Run)
run = runWith Nothing

sandboxed :: (String -> IO ()) -> IO ()
sandboxed use = findExecutable "bwrap" >>= maybe (pure ()) (const (use "bwrap"))

outside :: FilePath
outside = ".haskell-agent-sandbox-probe"

workspace :: String -> IO FilePath
workspace name = do
  root <- Support.freshRoot name
  createDirectoryIfMissing True root
  pure root

tests :: [TestTree]
tests =
  [ testCase "a command that succeeds exits with zero" $ do
      cwd <- workspace "check-pass"
      finished <- Support.ok <$> run cwd 10 "true"
      assertEqual "ending" (Check.Exited 0) finished.ending
  , testCase "a command that fails keeps its status and both output streams" $ do
      cwd <- workspace "check-fail"
      writeFile (cwd </> "present") ""
      finished <- Support.ok <$> run cwd 10 "ls present absent"
      assertBool "status" (finished.ending `notElem` [Check.Exited 0, Check.Expired])
      assertBool "stdout" ("present" `elem` finished.output)
      assertBool "stderr" (any (Text.isInfixOf "absent") finished.output)
  , testCase "it runs in the given directory" $ do
      cwd <- workspace "check-cwd"
      writeFile (cwd </> "marker") ""
      finished <- Support.ok <$> run cwd 10 "ls"
      assertEqual "listing" ["marker"] finished.output
  , testCase "a command that does not end is stopped" $ do
      cwd <- workspace "check-slow"
      finished <- Support.ok <$> run cwd 0.3 "sleep 30"
      assertEqual "ending" Check.Expired finished.ending
  , testCase "a missing program is an error, not a verdict" $ do
      cwd <- workspace "check-missing"
      finished <- run cwd 10 "no-such-program-for-the-check"
      assertBool "refused" (isLeft finished)
      assertBool
        "explained"
        (Text.isInfixOf "was not found on PATH" (Support.errorMessage finished))
  , testCase "only listed variables reach the command" $ do
      cwd <- workspace "check-environment"
      setEnv "HASKELL_AGENT_TEST_SECRET" "leaked"
      writeFile
        (cwd </> "show.sh")
        "echo \"secret=$HASKELL_AGENT_TEST_SECRET path=${PATH:+set}\"\n"
      finished <- Support.ok <$> run cwd 10 "sh show.sh"
      assertEqual "output" ["secret= path=set"] finished.output
  , testCase "a sandbox that cannot be found refuses to run the command" $ do
      cwd <- workspace "check-no-sandbox"
      finished <- runWith (Just "./missing-bwrap.exe") cwd 10 "touch ran"
      ran <- doesFileExist (cwd </> "ran")
      assertBool "refused" (isLeft finished)
      assertBool
        "explained"
        (Text.isInfixOf "not run without a sandbox" (Support.errorMessage finished))
      assertBool "nothing ran" (not ran)
  , testCase "a sandboxed command keeps only what it writes in the working directory" $
      sandboxed $ \bubblewrap -> do
        cwd <- workspace "check-sandboxed"
        home <- getHomeDirectory
        removePathForcibly (home </> outside)
        writeFile
          (cwd </> "write.sh")
          ("touch inside && touch \"$HOME/" <> outside <> "\" && echo wrote; ls /run | wc -l\n")
        finished <- Support.ok <$> runWith (Just bubblewrap) cwd 20 "sh write.sh"
        inside <- doesFileExist (cwd </> "inside")
        escaped <- doesFileExist (home </> outside)
        removePathForcibly (home </> outside)
        assertEqual "ending" (Check.Exited 0) finished.ending
        assertEqual "home looked writable and /run is empty" ["wrote", "0"] finished.output
        assertBool "kept in the working directory" inside
        assertBool "nothing left outside" (not escaped)
  , testCase "a sandboxed command has no network" $
      sandboxed $ \bubblewrap -> do
        cwd <- workspace "check-network"
        writeFile (cwd </> "net.sh") "grep -c : /proc/net/dev\n"
        finished <- Support.ok <$> runWith (Just bubblewrap) cwd 20 "sh net.sh"
        assertEqual "only loopback" ["1"] finished.output
  ]
