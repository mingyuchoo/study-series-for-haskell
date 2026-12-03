module Reasoning.PropertyTest
  ( Runner
  , Program
  , admitRunner
  , runnerText
  , fileName
  , invocation
  , admitProgram
  , programText
  , label
  , marker
  , missing
  , request
  , extract
  , verdict
  , briefing
  , maxProgramBytes
  , maxExtensionLength
  ) where

import Data.Char (isAsciiLower, isAsciiUpper, isDigit)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Unsafe (lengthWord8)
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Kernel.VerificationActivity (VerificationActivity)
import Kernel.VerificationActivity qualified as Activity
import Reasoning.Claim (Claim)
import Reasoning.Claim qualified as Claim
import Reasoning.Draft qualified as Draft
import Reasoning.ProjectCheck (Command, Run)
import Reasoning.ProjectCheck qualified as ProjectCheck

data Runner = Runner
  { suffix :: Text
  , launch :: Command
  }
  deriving stock (Eq, Show)

newtype Program = Program Text
  deriving stock (Eq, Show)

maxProgramBytes :: Int
maxProgramBytes = 16 * 1024

maxExtensionLength :: Int
maxExtensionLength = 8

label :: Text
label = "property"

marker :: Text
marker = "COUNTEREXAMPLE"

missing :: Text
missing = "The reply did not contain a fenced code block labelled property."

alphanumeric :: Char -> Bool
alphanumeric character = isAsciiLower character || isAsciiUpper character || isDigit character

admitRunner :: Text -> Either Error Runner
admitRunner text = case Text.words text of
  suffix : rest@(_ : _)
    | Text.all alphanumeric suffix && Text.length suffix <= maxExtensionLength ->
        Runner suffix <$> ProjectCheck.admit (Text.unwords rest)
  _ ->
    Left
      ( Error.InvalidInput
          "Give a file extension of letters and digits, then the command, for example: /runner py python3"
      )

fileName :: Runner -> Text
fileName runner = "haskell-agent-property." <> runner.suffix

invocation :: Runner -> Command
invocation runner = ProjectCheck.extend runner.launch [fileName runner]

runnerText :: Runner -> Text
runnerText = ProjectCheck.toText . invocation

admitProgram :: Text -> Either Text Program
admitProgram text
  | Text.null (Text.strip text) = Left "The property block is empty."
  | lengthWord8 text > maxProgramBytes = Left "The property test is longer than 16 KiB."
  | Text.any (== '\NUL') text = Left "The property test contains a NUL character."
  | otherwise = Right (Program (Text.stripEnd text <> "\n"))

programText :: Program -> Text
programText (Program text) = text

request :: Runner -> Claim -> Text
request runner claim =
  Text.intercalate
    "\n"
    [ "Write a property test that searches for a counterexample to the claim below about the code in this directory."
    , ""
    , "Claim: " <> Claim.toText claim
    , ""
    , "Rules:"
    , "- Reply with one fenced code block labelled `"
        <> label
        <> "` holding one complete program. After the user has read it, it is saved as "
        <> fileName runner
        <> " in this directory and run for you as `"
        <> runnerText runner
        <> "`."
    , "- You may read the code first. Do not write that file, do not run the test and do not change any file."
    , "- Call the real code in this directory. Do not copy or reimplement it."
    , "- Try at least 1000 inputs with a fixed random seed, and include small and boundary inputs. Use only the language's standard library and the project's own code."
    , "- When an input breaks the claim, print a line that starts with `"
        <> marker
        <> ":` followed by that input and what the code returned, then exit with status 1."
    , "- When no input breaks the claim, print how many inputs were tried and exit with status 0."
    ]

extract :: Text -> Maybe Text
extract reply = case reverse [body | (opened, body) <- Draft.fenced reply, opened == label] of
  block : _ -> Just block
  [] -> Nothing

found :: [Text] -> [Text]
found = dropWhile (not . Text.isPrefixOf marker . Text.stripStart)

verdict :: Claim -> Run -> VerificationActivity
verdict claim run = case run.ending of
  ProjectCheck.Exited 0 ->
    Activity.Unrefuted {claim = shown, seconds = run.seconds, output = lastLines 3 legible}
  ProjectCheck.Exited status
    | evidence@(_ : _) <- found legible ->
        Activity.Countered {claim = shown, seconds = run.seconds, output = evidence}
    | otherwise ->
        Activity.Untested
          { claim = shown
          , reason =
              "The test exited with status "
                <> Text.pack (show status)
                <> " without reporting a counterexample; it may be broken."
          , output = legible
          }
  ProjectCheck.Expired ->
    Activity.Untested
      { claim = shown
      , reason = "The test did not finish within " <> Text.pack (show run.seconds) <> " seconds."
      , output = []
      }
  where
    shown = Claim.toText claim
    legible = ProjectCheck.excerpt run.output
    lastLines count = reverse . take count . reverse

briefing :: VerificationActivity -> Maybe Text
briefing = \case
  Activity.Countered {claim, output} ->
    Just
      ( Text.intercalate
          "\n"
          ( [ "The harness ran the property test for the claim \""
                <> claim
                <> "\" and it reported a counterexample:"
            , "```"
            ]
              <> output
              <> ["```"]
          )
      )
  _ -> Nothing
