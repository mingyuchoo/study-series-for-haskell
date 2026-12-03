module SystemPromptTest (tests) where

import Chat.Prompt qualified as Prompt
import Data.ByteString qualified as ByteString
import Data.Text qualified as Text
import Data.Text.Encoding qualified as Text
import Infrastructure.Profile qualified as Profile
import Infrastructure.SystemPrompt qualified as SystemPrompt
import Kernel.Error qualified as Error
import Support qualified
import System.FilePath (takeFileName, (</>))
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertEqual, testCase)

isInvalid :: Either Error.Error a -> Bool
isInvalid = \case
  Left (Error.InvalidInput _) -> True
  _ -> False

tests :: [TestTree]
tests =
  [ testCase "file lives in the provider profile" $ do
      profile <- Support.profile "system-prompt-path"
      assertEqual
        "path"
        (Profile.home profile </> "system-prompt.md")
        (SystemPrompt.path profile)
      assertEqual "name" "system-prompt.md" (takeFileName (SystemPrompt.path profile))
  , testCase "missing and blank files keep runtime defaults" $ do
      profile <- Support.profile "system-prompt-missing"
      missing <- SystemPrompt.load profile
      assertEqual "missing" (Right Nothing) missing
      writeFile (SystemPrompt.path profile) " \n\t\n"
      blank <- SystemPrompt.load profile
      assertEqual "blank" (Right Nothing) blank
  , testCase "content is trimmed UTF-8" $ do
      profile <- Support.profile "system-prompt-content"
      ByteString.writeFile
        (SystemPrompt.path profile)
        (Text.encodeUtf8 "\n# 규칙\n- 한국어로 답하라.\n\n")
      loaded <- SystemPrompt.load profile
      assertEqual "text" (Right (Just "# 규칙\n- 한국어로 답하라.")) loaded
  , testCase "invalid files are rejected" $ do
      profile <- Support.profile "system-prompt-invalid"
      ByteString.writeFile (SystemPrompt.path profile) "\xff\xfe"
      undecodable <- SystemPrompt.load profile
      assertBool "not UTF-8" (isInvalid undecodable)
      writeFile
        (SystemPrompt.path profile)
        (replicate (Prompt.maxSystemPromptBytes + 1) 'x')
      oversized <- SystemPrompt.load profile
      assertBool "too large" (isInvalid oversized)
  , testCase "attach sets the prompt option" $ do
      profile <- Support.profile "system-prompt-attach"
      writeFile (SystemPrompt.path profile) "Be brief."
      let request = Prompt.Prompt {text = "hi", sessionId = Nothing, options = Prompt.defaultOptions}
      attached <- SystemPrompt.attach profile request
      assertEqual
        "option"
        (Right (Just (Text.pack "Be brief.")))
        (fmap (\prompt -> prompt.options.systemPrompt) attached)
  , testCase "attach keeps an instruction the turn already carries" $ do
      profile <- Support.profile "system-prompt-combine"
      let request =
            Prompt.Prompt
              { text = "hi"
              , sessionId = Nothing
              , options = Prompt.defaultOptions {Prompt.systemPrompt = Just "Add claims."}
              }
      alone <- SystemPrompt.attach profile request
      assertEqual
        "without a file"
        (Right (Just (Text.pack "Add claims.")))
        (fmap (\prompt -> prompt.options.systemPrompt) alone)
      writeFile (SystemPrompt.path profile) "Be brief."
      both <- SystemPrompt.attach profile request
      assertEqual
        "with a file"
        (Right (Just (Text.pack "Be brief.\n\nAdd claims.")))
        (fmap (\prompt -> prompt.options.systemPrompt) both)
  ]
