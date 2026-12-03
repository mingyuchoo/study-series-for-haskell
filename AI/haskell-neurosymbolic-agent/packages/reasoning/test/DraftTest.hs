module DraftTest (tests) where

import Data.Text (Text)
import Data.Text qualified as Text
import Reasoning.Draft qualified as Draft
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertEqual, testCase)

reply :: [Text] -> Text
reply = Text.intercalate "\n"

tests :: [TestTree]
tests =
  [ testCase "a lean block is extracted" $
      assertEqual
        "block"
        (Just "intro n\n  omega")
        (Draft.extract (reply ["Here it is:", "```lean", "intro n", "  omega", "```", "Done."]))
  , testCase "the last lean block wins" $
      assertEqual
        "block"
        (Just "second")
        (Draft.extract (reply ["```lean", "first", "```", "```lean4", "second", "```"]))
  , testCase "the label is case insensitive and may be indented" $
      assertEqual
        "block"
        (Just "simp")
        (Draft.extract (reply ["  ```Lean  ", "simp", "  ```"]))
  , testCase "other labels are skipped" $
      assertEqual
        "block"
        (Just "rfl")
        ( Draft.extract
            (reply ["```lean", "rfl", "```", "```haskell", "main", "```", "```", "x", "```"])
        )
  , testCase "an unlabelled block is not accepted" $
      assertEqual "block" Nothing (Draft.extract (reply ["```", "rfl", "```"]))
  , testCase "an unclosed block is not accepted" $
      assertEqual "block" Nothing (Draft.extract (reply ["```lean", "rfl"]))
  , testCase "a reply without a block has nothing" $
      assertEqual "block" Nothing (Draft.extract "The claim is obviously true.")
  , testCase "carriage returns are removed" $
      assertEqual "block" (Just "rfl") (Draft.extract "```lean\r\nrfl\r\n```\r\n")
  , testCase "an empty block is extracted as empty" $
      assertEqual "block" (Just "") (Draft.extract (reply ["```lean", "```"]))
  ]
