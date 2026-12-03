module HistoryLogTest (tests) where

import Data.Text.Encoding qualified as Text
import Protocol.HistoryLog qualified as HistoryLog
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertEqual, testCase)

tests :: [TestTree]
tests =
  [ testCase "timestamps are ISO 8601 in UTC" $ do
      assertEqual "epoch" "1970-01-01T00:00:00Z" (HistoryLog.timestamp 0)
      assertEqual "leap day" "2000-02-29T00:00:00Z" (HistoryLog.timestamp 951782400)
      assertEqual "ordinary" "2026-12-02T10:15:30Z" (HistoryLog.timestamp 1796206530)
      assertEqual "year end" "2099-12-31T23:59:59Z" (HistoryLog.timestamp 4102444799)
  , testCase "entries are single lines with a fixed field order" $
      assertEqual
        "encoded"
        "{\"time\":\"t\",\"session\":null,\"cwd\":\"/w\",\"text\":\"a\\nb \\\"c\\\" 세계\"}"
        ( Text.decodeUtf8
            ( HistoryLog.encode
                HistoryLog.Entry {time = "t", session = Nothing, cwd = "/w", text = "a\nb \"c\" 세계"}
            )
        )
  , testCase "the newest entries come first and unreadable lines are skipped" $
      assertEqual
        "recalled"
        ["newest", "tab here", "kept"]
        ( HistoryLog.latest
            "{\"text\":\"kept\"}\nnot json\n{\"text\":42}\n{\"text\":\"   \"}\n{\"text\":\"tab\\there\"}\n{\"text\":\"newest\"}"
        )
  , testCase "a question repeated in a row is recalled once" $
      assertEqual
        "recalled"
        ["b", "a", "b"]
        ( HistoryLog.latest
            "{\"text\":\"b\"}\n{\"text\":\"a\"}\n{\"text\":\"a\"}\n{\"text\":\"b\"}\n"
        )
  ]
