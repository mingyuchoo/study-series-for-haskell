module InspectionTest
  ( tests
  ) where

import Presentation.Inspection (Inspection (..))
import Presentation.Inspection qualified as Inspection
import Reasoning.ProjectCheck qualified as ProjectCheck
import Reasoning.Repair qualified as Repair
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertEqual, assertFailure, testCase)

checked :: IO Inspection
checked = case ProjectCheck.admit "make test" of
  Right command -> pure Inspection.initial {check = Just command}
  Left _ -> assertFailure "the check command was refused"

tests :: [TestTree]
tests =
  [ testCase "a check is owed only after an altering tool, and only when one is set" $ do
      watched <- checked
      let altered = Inspection.noted Inspection.Altered ["a.hs"]
          looked = Inspection.noted Inspection.Unaltered []
      assertEqual "nothing ran" Inspection.Settled (Inspection.owes watched)
      assertEqual "only read" Inspection.Settled (Inspection.owes (looked watched))
      assertEqual "altered" Inspection.CheckDue (Inspection.owes (altered watched))
      assertEqual
        "stays altered"
        Inspection.CheckDue
        (Inspection.owes (looked (altered watched)))
      assertEqual
        "no check set"
        Inspection.Settled
        (Inspection.owes (altered Inspection.initial))
  , testCase "changed files are listed once each, in order" $ do
      let noted = Inspection.noted Inspection.Altered
          seen = noted ["b.hs", "a.hs"] (noted ["a.hs"] Inspection.initial)
      assertEqual "listed" ["a.hs", "b.hs"] seen.changed
  , testCase "an answered turn carries the debt forward and forgets the edits" $ do
      watched <- checked
      let answered = Inspection.answered (Inspection.noted Inspection.Altered ["a.hs"] watched)
          paid = Inspection.settled answered
      assertEqual "owed" Inspection.CheckDue answered.due
      assertEqual "edits forgotten" [] answered.changed
      assertEqual "not altered any more" Inspection.Unaltered answered.alteration
      assertEqual "paid" Inspection.Settled paid.due
      assertEqual "quiet turn owes nothing" Inspection.Settled (Inspection.answered watched).due
  , testCase "halting ends a repair and briefing replaces the report" $ do
      let asking = Inspection.initial {mend = Just (1, 3)}
          halted = Inspection.halted asking
          briefed = Inspection.briefed (Just "failed") Inspection.initial
      assertEqual "no pending request" Nothing halted.mend
      assertBool "repair is idle again" (halted.repair == Repair.idle)
      assertEqual "report" (Just "failed") briefed.briefing
      assertEqual "used up" Nothing (Inspection.briefed Nothing briefed).briefing
  ]
