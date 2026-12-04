module RepairTest (tests) where

import Data.Either (isLeft)
import Data.Text (Text)
import Data.Text qualified as Text
import GHC.Stack (HasCallStack)
import Reasoning.Repair (Move (..), Outcome (..), Repair (..), Signal (..))
import Reasoning.Repair qualified as Repair
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertEqual, testCase)

limit :: (HasCallStack) => Text -> Repair.Limit
limit = either (error . show) id . Repair.admit

run :: Repair.Limit -> [Signal] -> (Repair, [Move])
run allowed = foldl advance (Repair.idle, [])
  where
    advance (state, moves) signal =
      let (next, move) = Repair.step allowed state signal
       in (next, moves <> [move])

tests :: [TestTree]
tests =
  [ testCase "the number of attempts is between one and the maximum" $ do
      assertEqual "three" 3 (Repair.allowed (limit " 3 "))
      assertEqual "maximum" Repair.maxAttempts (Repair.allowed (limit "5"))
      assertBool "zero" (isLeft (Repair.admit "0"))
      assertBool "too many" (isLeft (Repair.admit "6"))
      assertBool "negative" (isLeft (Repair.admit "-1"))
      assertBool "not a number" (isLeft (Repair.admit "3x"))
      assertBool "empty" (isLeft (Repair.admit ""))
  , testCase "a failed check asks for a repair and a passing one ends it" $
      assertEqual
        "moves"
        (Resting, [Ask {attempt = 1, limit = 2}, Stop Repaired {attempts = 1}])
        (run (limit "2") [Broke, Fixed])
  , testCase "repairs stop when the attempts are used up" $
      assertEqual
        "moves"
        ( Resting
        ,
          [ Ask {attempt = 1, limit = 2}
          , Ask {attempt = 2, limit = 2}
          , Stop Exhausted {attempts = 2}
          ]
        )
        (run (limit "2") [Broke, Broke, Broke])
  , testCase "a repair turn that changed nothing stops the repair" $
      assertEqual
        "moves"
        (Resting, [Ask {attempt = 1, limit = 3}, Stop Unchanged {attempts = 1}])
        (run (limit "3") [Broke, Stalled])
  , testCase "nothing happens outside a repair" $
      assertEqual
        "moves"
        (Resting, [Wait, Wait, Wait])
        (run (limit "3") [Fixed, Stalled, Halted])
  , testCase "halting forgets the attempts made" $
      assertEqual
        "moves"
        ( Mending {attempt = 1}
        , [Ask {attempt = 1, limit = 1}, Wait, Ask {attempt = 1, limit = 1}]
        )
        (run (limit "1") [Broke, Halted, Broke])
  , testCase "the request says who is asking and what not to do" $ do
      let asked = Repair.request 2 3
      assertBool "attempt" ("attempt 2 of 3" `Text.isInfixOf` asked)
      assertBool "author" ("the user did not write this message" `Text.isInfixOf` asked)
      assertBool "tests" ("Do not weaken, skip or delete tests" `Text.isInfixOf` asked)
      assertBool "rerun" ("Do not run the check yourself" `Text.isInfixOf` asked)
  ]
