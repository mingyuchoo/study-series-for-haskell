module PropertyRunTest (tests) where

import Application.Roles.Prober qualified as Prober
import Data.Either (isLeft)
import Data.Text (Text)
import Data.Text qualified as Text
import Infrastructure.ProjectCheck qualified as ProjectCheck
import Infrastructure.PropertyTest qualified as PropertyTest
import Kernel.Error (Error)
import Reasoning.ProjectCheck (Run)
import Reasoning.ProjectCheck qualified as Check
import Reasoning.PropertyTest qualified as Property
import Support qualified
import System.Directory (createDirectoryIfMissing, doesFileExist, listDirectory)
import System.FilePath ((</>))
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertEqual, testCase)

probe :: FilePath -> Double -> Text -> IO (Either Error Run)
probe cwd timeout program =
  (PropertyTest.make ProjectCheck.Settings {cwd, timeout, sandbox = Nothing}).run
    (either (error . show) id (Property.admitRunner "sh sh"))
    (either (error . Text.unpack) id (Property.admitProgram program))

workspace :: String -> IO FilePath
workspace name = do
  root <- Support.freshRoot name
  createDirectoryIfMissing True root
  pure root

tests :: [TestTree]
tests =
  [ testCase "the program runs in the project directory and is removed afterwards" $ do
      cwd <- workspace "property-pass"
      writeFile (cwd </> "data") "seven\n"
      finished <- Support.ok <$> probe cwd 10 "cat data\necho \"$0\"\n"
      assertEqual "ending" (Check.Exited 0) finished.ending
      assertEqual "output" ["seven", "haskell-agent-property.sh"] finished.output
      remaining <- listDirectory cwd
      assertEqual "removed" ["data"] remaining
  , testCase "the exit status of the program is kept" $ do
      cwd <- workspace "property-fail"
      finished <- Support.ok <$> probe cwd 10 "echo COUNTEREXAMPLE: 3\nexit 1\n"
      assertEqual "ending" (Check.Exited 1) finished.ending
      assertEqual "output" ["COUNTEREXAMPLE: 3"] finished.output
  , testCase "an existing file is not overwritten or removed" $ do
      cwd <- workspace "property-existing"
      writeFile (cwd </> "haskell-agent-property.sh") "echo mine\n"
      finished <- probe cwd 10 "echo theirs\n"
      assertBool "refused" (isLeft finished)
      assertBool
        "explained"
        (Text.isInfixOf "never overwritten" (Support.errorMessage finished))
      kept <- readFile (cwd </> "haskell-agent-property.sh")
      assertEqual "kept" "echo mine\n" kept
  , testCase "a program that does not end is stopped and removed" $ do
      cwd <- workspace "property-slow"
      finished <- Support.ok <$> probe cwd 0.3 "sleep 30\n"
      assertEqual "ending" Check.Expired finished.ending
      left <- doesFileExist (cwd </> "haskell-agent-property.sh")
      assertBool "removed" (not left)
  ]
