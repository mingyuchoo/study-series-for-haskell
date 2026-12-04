module PathCompletionTest (tests) where

import Data.Text qualified as Text
import Presentation.PathCompletion qualified as PathCompletion
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertEqual, testCase)

tests :: [TestTree]
tests =
  [ testCase "only a /cd line has a path to complete" $ do
      assertEqual "path" (Just "pro") (PathCompletion.typed "/cd pro")
      assertEqual "spaces" (Just "pro") (PathCompletion.typed "/cd   pro")
      assertEqual "empty" (Just "") (PathCompletion.typed "/cd ")
      assertEqual "no space yet" Nothing (PathCompletion.typed "/cd")
      assertEqual "message" Nothing (PathCompletion.typed "cd pro")
      assertEqual "other command" Nothing (PathCompletion.typed "/check pro")
  , testCase "nothing matching is reported" $
      assertEqual "none" PathCompletion.NoMatch (PathCompletion.apply "pro" [])
  , testCase "a single match is filled in with a separator" $ do
      assertEqual
        "here"
        (PathCompletion.Filled "projects/")
        (PathCompletion.apply "pro" ["projects"])
      assertEqual
        "below"
        (PathCompletion.Filled "~/work/projects/")
        (PathCompletion.apply "~/work/pro" ["projects"])
  , testCase "several matches fill in what they share" $ do
      assertEqual
        "shared"
        (PathCompletion.Narrowed "src/pro" ["projects", "protocol", "proofs"])
        (PathCompletion.apply "src/p" ["projects", "protocol", "proofs"])
      assertEqual
        "nothing shared"
        (PathCompletion.Narrowed "src/" ["app", "test"])
        (PathCompletion.apply "src/" ["app", "test"])
  , testCase "a long listing is cut short" $ do
      let names = map (Text.pack . ("d" <>) . show) [1 :: Int .. 15]
          shown = PathCompletion.listing names
      assertBool "first" ("d1/" `Text.isInfixOf` shown)
      assertBool "cut" (not ("d13/" `Text.isInfixOf` shown))
      assertBool "counted" ("3 more" `Text.isInfixOf` shown)
  ]
