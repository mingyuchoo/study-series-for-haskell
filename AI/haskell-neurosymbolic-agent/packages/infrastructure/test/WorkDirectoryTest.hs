module WorkDirectoryTest (tests) where

import Data.Either (isLeft)
import Data.Text qualified as Text
import Infrastructure.WorkDirectory qualified as WorkDirectory
import Support qualified
import System.Directory (canonicalizePath, createDirectoryIfMissing, getHomeDirectory)
import System.FilePath ((</>))
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertEqual, testCase)

workspace :: String -> IO FilePath
workspace name = do
  root <- Support.freshRoot name
  createDirectoryIfMissing True (root </> "project" </> "nested")
  canonicalizePath root

tests :: [TestTree]
tests =
  [ testCase "a relative path is taken from the base directory" $ do
      root <- workspace "workdir-relative"
      resolved <- Support.ok <$> WorkDirectory.resolve root "project"
      assertEqual "directory" (root </> "project") resolved
  , testCase "an absolute path ignores the base directory" $ do
      root <- workspace "workdir-absolute"
      resolved <- Support.ok <$> WorkDirectory.resolve "/" (root </> "project")
      assertEqual "directory" (root </> "project") resolved
  , testCase "dots and a trailing separator are removed" $ do
      root <- workspace "workdir-normal"
      resolved <-
        Support.ok <$> WorkDirectory.resolve (root </> "project" </> "nested") "../nested/"
      assertEqual "directory" (root </> "project" </> "nested") resolved
  , testCase "a tilde is the home directory" $ do
      root <- workspace "workdir-home"
      home <- getHomeDirectory >>= canonicalizePath
      resolved <- Support.ok <$> WorkDirectory.resolve root "~"
      assertEqual "directory" home resolved
  , testCase "a missing directory is refused" $ do
      root <- workspace "workdir-missing"
      resolved <- WorkDirectory.resolve root "absent"
      assertBool "refused" (isLeft resolved)
      assertBool "explained" (Text.isInfixOf "Not a directory" (Support.errorMessage resolved))
  , testCase "a file is refused" $ do
      root <- workspace "workdir-file"
      writeFile (root </> "plain") ""
      resolved <- WorkDirectory.resolve root "plain"
      assertBool "refused" (isLeft resolved)
  ]
