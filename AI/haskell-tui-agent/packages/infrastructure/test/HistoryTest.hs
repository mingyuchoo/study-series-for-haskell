module HistoryTest (tests) where

import Data.Aeson (Value (Null, String), (.=))
import Data.Aeson qualified as Aeson
import Data.Aeson.Key qualified as Key
import Data.Aeson.KeyMap qualified as KeyMap
import Data.ByteString qualified as ByteString
import Data.ByteString.Char8 qualified as Char8
import Data.Maybe (listToMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding qualified as Text
import Infrastructure.History qualified as History
import Infrastructure.Profile qualified as Profile
import Kernel.Error qualified as Error
import PlatformSupport qualified
import Support qualified
import System.Directory (createDirectory)
import System.FilePath ((</>))
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertEqual, testCase)

entries :: FilePath -> IO [Maybe Value]
entries location = map Aeson.decodeStrict . Char8.lines <$> ByteString.readFile location

field :: Text -> Maybe Value -> Maybe Value
field name = \case
  Just (Aeson.Object fields) -> KeyMap.lookup (Key.fromText name) fields
  _ -> Nothing

line :: Text -> ByteString.ByteString
line text = ByteString.toStrict (Aeson.encode (Aeson.object ["text" .= text])) <> "\n"

tests :: [TestTree]
tests =
  [ testCase "timestamps are ISO 8601 in UTC" $ do
      assertEqual "epoch" "1970-01-01T00:00:00Z" (History.timestamp 0)
      assertEqual "leap day" "2000-02-29T00:00:00Z" (History.timestamp 951782400)
      assertEqual "ordinary" "2026-12-02T10:15:30Z" (History.timestamp 1796206530)
      assertEqual "year end" "2099-12-31T23:59:59Z" (History.timestamp 4102444799)
  , testCase "entries are single lines with a fixed field order" $
      assertEqual
        "encoded"
        "{\"time\":\"t\",\"session\":null,\"cwd\":\"/w\",\"text\":\"a\\nb \\\"c\\\" 세계\"}"
        ( Text.decodeUtf8
            ( History.encode
                History.Entry {time = "t", session = Nothing, cwd = "/w", text = "a\nb \"c\" 세계"}
            )
        )
  , testCase "a missing file is an empty history" $ do
      profile <- Support.profile "history-missing"
      assertEqual "path" (Profile.home profile </> "history.jsonl") (History.path profile)
      loaded <- History.recent profile
      assertEqual "empty" (Right []) loaded
  , testCase "appended questions are recalled newest first" $ do
      profile <- Support.profile "history-append"
      first <- History.append profile "/work" Nothing "first question"
      second <- History.append profile "/work" (Just "s1") "second\nquestion"
      repeated <- History.append profile "/work" (Just "s1") "second\nquestion"
      assertEqual "written" [Right (), Right (), Right ()] [first, second, repeated]
      loaded <- History.recent profile
      assertEqual "recalled" (Right ["second question", "first question"]) loaded
      written <- entries (History.path profile)
      assertEqual "one line each" 3 (length written)
      assertEqual
        "sessions"
        [Just Null, Just (String "s1"), Just (String "s1")]
        (map (field "session") written)
      assertEqual
        "text is kept verbatim"
        (Just (String "second\nquestion"))
        (field "text" =<< listToMaybe (drop 1 written))
      assertEqual "cwd" (Just (String "/work")) (field "cwd" =<< listToMaybe written)
      private <- PlatformSupport.hasMode 0o600 (History.path profile)
      assertBool "private" private
  , testCase "hand-edited files are read leniently" $ do
      profile <- Support.profile "history-edited"
      ByteString.writeFile (History.path profile) $
        line "kept"
          <> "not json\n"
          <> "{\"text\":42}\n"
          <> "\n"
          <> line "   "
          <> "{\"text\":\"extra fields\",\"note\":true}\n"
          <> line "tab\there"
          <> "{\"text\":\"no newline at the end\"}"
      loaded <- History.recent profile
      assertEqual
        "recalled"
        (Right ["no newline at the end", "tab here", "extra fields", "kept"])
        loaded
  , testCase "only the newest entries are recalled" $ do
      profile <- Support.profile "history-limit"
      let numbered = [Text.pack (show index) | index <- [1 .. History.maxRecalled + 5]]
      ByteString.writeFile (History.path profile) (foldMap line numbered)
      loaded <- History.recent profile
      assertEqual "count" (Right History.maxRecalled) (length <$> loaded)
      assertEqual
        "newest"
        (Right [Text.pack (show (History.maxRecalled + 5))])
        (take 1 <$> loaded)
  , testCase "only the tail of a huge file is read" $ do
      profile <- Support.profile "history-tail"
      let filler = Text.replicate 1024 "x"
          count = fromInteger History.maxTailBytes `div` 1024 + 64
      ByteString.writeFile
        (History.path profile)
        (line "oldest" <> ByteString.concat (replicate count (line filler)) <> line "newest")
      loaded <- History.recent profile
      assertEqual "tail" (Right ["newest", filler]) loaded
  , testCase "an unusable file is reported" $ do
      profile <- Support.profile "history-directory"
      createDirectory (History.path profile)
      written <- History.append profile "/work" Nothing "question"
      loaded <- History.recent profile
      let unavailable = \case
            Left (Error.ProfileUnavailable _) -> True
            _ -> False
      assertBool "append" (unavailable written)
      assertEqual "a directory is not a history" (Right []) loaded
  , testCase "recent sessions deduplicate across history and sessions files newest first" $ do
      profile <- Support.profile "history-sessions"
      _ <- History.append profile "/work" Nothing "no session yet"
      _ <- History.append profile "/work" (Just "s1") "from history"
      _ <- History.recordSession profile "/work" "s2" "second\nsession"
      _ <- History.recordSession profile "/work" "s1" "latest on s1"
      loaded <- History.recentSessions profile
      assertEqual
        "session ids and previews"
        (Right [("s1", "latest on s1"), ("s2", "second session")])
        (fmap (map (\info -> (info.id, info.preview))) loaded)
  ]
