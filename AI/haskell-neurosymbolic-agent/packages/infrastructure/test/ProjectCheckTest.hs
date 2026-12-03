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
import System.Directory (createDirectoryIfMissing)
import System.FilePath ((</>))
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertEqual, testCase)

run :: FilePath -> Double -> Text -> IO (Either Error Run)
run cwd timeout text =
  (ProjectCheck.make ProjectCheck.Settings {cwd, timeout}).run
    (either (error . show) id (Check.admit text))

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
  ]
