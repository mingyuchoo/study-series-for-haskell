module Reasoning.ProjectCheck
  ( Command
  , Ending (..)
  , Run (..)
  , admit
  , toText
  , program
  , arguments
  , extend
  , excerpt
  , verdict
  , briefing
  , attach
  , maxCommandLength
  , maxOutputLines
  , maxLineLength
  ) where

import Data.Char (isControl)
import Data.Text (Text)
import Data.Text qualified as Text
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Kernel.VerificationActivity (VerificationActivity)
import Kernel.VerificationActivity qualified as Activity

data Command = Command
  { executable :: Text
  , parameters :: [Text]
  }
  deriving stock (Eq, Show)

data Ending
  = Exited Int
  | Expired
  deriving stock (Eq, Show)

data Run = Run
  { ending :: Ending
  , seconds :: Int
  , output :: [Text]
  }
  deriving stock (Eq, Show)

maxCommandLength :: Int
maxCommandLength = 512

maxOutputLines :: Int
maxOutputLines = 20

maxLineLength :: Int
maxLineLength = 200

admit :: Text -> Either Error Command
admit text
  | Text.any isControl stripped =
      Left (Error.InvalidInput "The check command must not contain control characters")
  | Text.length stripped > maxCommandLength =
      Left (Error.InvalidInput "The check command must be at most 512 characters")
  | otherwise = case Text.words stripped of
      [] -> Left (Error.InvalidInput "The check command must name a program")
      executable : parameters -> Right Command {executable, parameters}
  where
    stripped = Text.strip text

program :: Command -> Text
program command = command.executable

arguments :: Command -> [Text]
arguments command = command.parameters

extend :: Command -> [Text] -> Command
extend command extra = command {parameters = command.parameters <> extra}

toText :: Command -> Text
toText command = Text.unwords (command.executable : command.parameters)

finalByte :: Char -> Bool
finalByte character = character >= '@' && character <= '~'

plain :: Text -> Text
plain text = case Text.breakOn "\ESC" text of
  (before, rest)
    | Text.null rest -> before
    | Just escape <- Text.stripPrefix "\ESC[" rest ->
        before <> plain (Text.drop 1 (Text.dropWhile (not . finalByte) escape))
    | otherwise -> before <> plain (Text.drop 1 rest)

legible :: Text -> Text
legible = Text.take maxLineLength . Text.filter (not . isControl) . Text.replace "\t" " " . plain

excerpt :: [Text] -> [Text]
excerpt = reverse . take maxOutputLines . reverse . filter (not . Text.null) . map legible

verdict :: Command -> Run -> VerificationActivity
verdict command run = case run.ending of
  Exited 0 -> Activity.Passed {command = shown, seconds = run.seconds}
  Exited status ->
    Activity.Broken
      { command = shown
      , status
      , seconds = run.seconds
      , output = excerpt run.output
      }
  Expired -> Activity.Overran {command = shown, seconds = run.seconds}
  where
    shown = toText command

briefing :: VerificationActivity -> Maybe Text
briefing = \case
  Activity.Broken {command, status, output} ->
    Just
      ( Text.intercalate
          "\n"
          ( [ "The project check `"
                <> command
                <> "` was run by the harness after your last turn and failed with exit status "
                <> Text.pack (show status)
                <> ". The end of its output:"
            , "```"
            ]
              <> output
              <> ["```"]
          )
      )
  Activity.Overran {command, seconds} ->
    Just
      ( "The project check `"
          <> command
          <> "` was run by the harness after your last turn and did not finish within "
          <> Text.pack (show seconds)
          <> " seconds."
      )
  _ -> Nothing

attach :: Maybe Text -> Text -> Text
attach = \case
  Nothing -> id
  Just report -> ((report <> "\n\n") <>)
