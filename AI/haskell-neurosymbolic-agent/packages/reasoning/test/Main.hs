module Main (main) where

import AdmissionTest qualified
import AuditTest qualified
import DefinitionsTest qualified
import DraftTest qualified
import LibraryTest qualified
import PolicyTest qualified
import ProjectCheckTest qualified
import PropertyTestTest qualified
import RepairTest qualified
import RequestTest qualified
import Test.Tasty (defaultMain, testGroup)
import VerificationTest qualified

main :: IO ()
main =
  defaultMain $
    testGroup
      "reasoning"
      [ testGroup "policy" PolicyTest.tests
      , testGroup "draft" DraftTest.tests
      , testGroup "admission" AdmissionTest.tests
      , testGroup "library" LibraryTest.tests
      , testGroup "audit" AuditTest.tests
      , testGroup "definitions" DefinitionsTest.tests
      , testGroup "request" RequestTest.tests
      , testGroup "verification" VerificationTest.tests
      , testGroup "project check" ProjectCheckTest.tests
      , testGroup "property test" PropertyTestTest.tests
      , testGroup "repair" RepairTest.tests
      ]
