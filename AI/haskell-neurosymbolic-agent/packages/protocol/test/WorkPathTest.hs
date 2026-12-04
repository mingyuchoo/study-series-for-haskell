module WorkPathTest (tests) where

import Protocol.WorkPath qualified as WorkPath
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertEqual, testCase)

locate :: FilePath -> FilePath
locate = WorkPath.locate "/home/me" "/work"

tests :: [TestTree]
tests =
  [ testCase "a relative path is taken from the base directory" $
      assertEqual "relative" "/work/../other" (locate "../other")
  , testCase "an absolute path ignores the base directory" $
      assertEqual "absolute" "/opt/project" (locate "/opt/project")
  , testCase "a leading tilde is the home directory" $ do
      assertEqual "alone" "/home/me" (locate "~")
      assertEqual "below" "/home/me/projects/demo" (locate "~/projects/demo")
  , testCase "matching names are sorted and hidden ones are left out" $ do
      let names = ["src", ".git", "scripts", "bench", ".github"]
      assertEqual "prefix" ["scripts", "src"] (WorkPath.matching "s" names)
      assertEqual "all" ["bench", "scripts", "src"] (WorkPath.matching "" names)
      assertEqual "hidden asked for" [".git", ".github"] (WorkPath.matching ".g" names)
      assertEqual "none" [] (WorkPath.matching "x" names)
  , testCase "a tilde elsewhere is an ordinary name" $ do
      assertEqual "other user" "/work/~other" (locate "~other")
      assertEqual "inside" "/work/a/~" (locate "a/~")
  ]
