module JsonLineTest (tests) where

import Data.ByteString.Char8 qualified as Char8
import Fixture qualified
import Kernel.Error qualified as Error
import Protocol.JsonLine qualified as JsonLine
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertEqual, testCase)

tests :: [TestTree]
tests =
  [ testCase "decodes objects" $
      assertEqual
        "object"
        (Fixture.parse "{'a':1}")
        (Fixture.ok (JsonLine.decode (Fixture.line "{'a':1}")))
  , testCase "rejects invalid JSON" $
      Fixture.checkError
        "invalid"
        (Error.ProtocolViolation "native runtime returned invalid JSON")
        (JsonLine.decode "Open the link")
  , testCase "rejects non-objects" $
      Fixture.checkError
        "array"
        (Error.ProtocolViolation "native runtime returned a non-object message")
        (JsonLine.decode "[1]")
  , testCase "rejects oversized lines" $
      Fixture.checkError
        "oversized"
        (Error.ProtocolViolation "native runtime line exceeds 16 MiB")
        (JsonLine.decode (Char8.replicate (JsonLine.maxBytes + 1) ' '))
  , testCase "encodes one line" $
      assertEqual
        "line"
        (Fixture.line "{'a':'x'}\n")
        (JsonLine.encode (Fixture.parse "{'a':'x'}"))
  ]
