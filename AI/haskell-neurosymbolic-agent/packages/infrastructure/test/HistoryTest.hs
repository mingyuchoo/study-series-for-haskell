module HistoryTest (tests) where

import Application.Roles.Chronicle (Chronicle (..))
import Data.Aeson (Value (Null, String), (.=))
import Data.Aeson qualified as Aeson
import Data.Aeson.Key qualified as Key
import Data.Aeson.KeyMap qualified as KeyMap
import Data.Bits ((.&.))
import Data.ByteString qualified as ByteString
import Data.ByteString.Char8 qualified as Char8
import Data.Maybe (listToMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Infrastructure.History qualified as History
import Infrastructure.Profile qualified as Profile
import Kernel.Error qualified as Error
import Kernel.Provider qualified as Provider
import Protocol.HistoryLog qualified as HistoryLog
import Support qualified
import System.Directory (createDirectory)
import System.FilePath (takeDirectory, (</>))
import System.Posix.Files (fileMode, getFileStatus)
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
  [ testCase "a missing file is an empty history" $ do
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
      status <- getFileStatus (History.path profile)
      assertEqual "private" 0o600 (fileMode status .&. 0o777)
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
      let numbered = [Text.pack (show index) | index <- [1 .. HistoryLog.maxRecalled + 5]]
      ByteString.writeFile (History.path profile) (foldMap line numbered)
      loaded <- History.recent profile
      assertEqual "count" (Right HistoryLog.maxRecalled) (length <$> loaded)
      assertEqual
        "newest"
        (Right [Text.pack (show (HistoryLog.maxRecalled + 5))])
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
  , testCase "the chronicle writes and reads the provider's own file" $ do
      profile <- Support.profile "history-chronicle"
      let chronicle = History.make (takeDirectory (Profile.home profile)) Provider.Claude "/work"
      written <- chronicle.append (Just "s1") "asked through the role"
      loaded <- chronicle.recent
      stored <- entries (History.path profile)
      assertEqual "written" (Right ()) written
      assertEqual "read back" (Right ["asked through the role"]) loaded
      assertEqual "working directory" [Just (String "/work")] (map (field "cwd") stored)
      assertEqual "session" [Just (String "s1")] (map (field "session") stored)
  ]
