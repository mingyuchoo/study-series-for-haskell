module Protocol.LeanProtocol
  ( Source (..)
  , arguments
  , environment
  , assemble
  , decode
  , axioms
  , report
  , unfinished
  ) where

import Data.Aeson (Value)
import Data.Char (isSpace)
import Data.List (partition)
import Data.Text (Text)
import Data.Text qualified as Text
import Kernel.Error (Error)
import Kernel.Error qualified as Error
import Protocol.JsonAccess qualified as Json
import Reasoning.Diagnostic (Diagnostic (Diagnostic))
import Reasoning.Diagnostic qualified as Diagnostic
import Reasoning.Inquiry (Inquiry)
import Reasoning.Inquiry qualified as Inquiry
import Reasoning.Proof qualified as Proof
import Reasoning.Report (Report (Report))
import Reasoning.Report qualified as Report
import Reasoning.Statement qualified as Statement

data Source = Source
  { text :: Text
  , bodyLine :: Int
  , bodyLength :: Int
  , indentation :: Int
  , axiomsLine :: Maybe Int
  }
  deriving stock (Eq, Show)

arguments :: Int -> [Text]
arguments memoryMegabytes =
  ["--json", "--stdin", "--threads=1", "--memory=" <> Text.pack (show memoryMegabytes)]

passedVariables :: [Text]
passedVariables = ["PATH", "HOME", "ELAN_HOME", "LANG"]

environment :: [(Text, Text)] -> [(Text, Text)]
environment = filter (\(name, _) -> name `elem` passedVariables || "LC_" `Text.isPrefixOf` name)

margin :: Int
margin = 2

indent :: Text -> Text
indent line
  | Text.null (Text.strip line) = ""
  | otherwise = Text.replicate margin " " <> line

assemble :: Inquiry -> Source
assemble = \case
  Inquiry.WellFormed statement ->
    let body = Text.lines (Statement.toText statement)
     in Source
          { text = Text.unlines (["#check (("] <> body <> [") : Prop)"])
          , bodyLine = 2
          , bodyLength = length body
          , indentation = 0
          , axiomsLine = Nothing
          }
  Inquiry.Holds statement proof ->
    let stated = map indent (Text.lines (Statement.toText statement))
        body = map indent (Text.lines (Proof.toText proof))
        bodyLine = length stated + 3
     in Source
          { text =
              Text.unlines
                ( ["theorem claim :"]
                    <> stated
                    <> [Text.replicate margin " " <> ":= by"]
                    <> body
                    <> ["#print axioms _root_.claim"]
                )
          , bodyLine
          , bodyLength = length body
          , indentation = margin
          , axiomsLine = Just (bodyLine + length body)
          }

severityOf :: Text -> Maybe Diagnostic.Severity
severityOf = \case
  "information" -> Just Diagnostic.Information
  "warning" -> Just Diagnostic.Warning
  "error" -> Just Diagnostic.Failure
  _ -> Nothing

required :: Text -> Maybe a -> Either Error a
required field = maybe (Left (Error.VerifierFailed ("Lean sent a message without " <> field))) Right

decode :: Value -> Either Error Diagnostic
decode json = do
  severity <-
    required "a known severity" (Json.string (Json.member "severity" json) >>= severityOf)
  message <- required "text" (Json.string (Json.member "data" json))
  line <- required "a line" (Json.int (Json.path ["pos", "line"] json))
  column <- required "a column" (Json.int (Json.path ["pos", "column"] json))
  pure Diagnostic {severity, line, column, message}

isName :: Text -> Bool
isName name =
  not (Text.null name)
    && Text.all (\character -> not (isSpace character) && character `notElem` ['[', ']']) name

axioms :: Text -> Maybe [Text]
axioms message
  | announcement == "'claim' does not depend on any axioms" = Just []
  | Just listed <- Text.stripPrefix "'claim' depends on axioms: [" announcement
  , Just inner <- Text.stripSuffix "]" listed
  , names <- map Text.strip (Text.splitOn "," inner)
  , all isName names =
      Just names
  | otherwise = Nothing
  where
    announcement = Text.strip message

announces :: Source -> Diagnostic -> Bool
announces source diagnostic =
  Just diagnostic.line == source.axiomsLine
    && diagnostic.severity == Diagnostic.Information

rebase :: Source -> Diagnostic -> Diagnostic
rebase source diagnostic
  | offset >= 0 && offset < source.bodyLength =
      Diagnostic
        { severity = diagnostic.severity
        , line = offset + 1
        , column = max 0 (diagnostic.column - source.indentation)
        , message = diagnostic.message
        }
  | otherwise =
      Diagnostic
        { severity = diagnostic.severity
        , line = 1
        , column = 0
        , message = diagnostic.message
        }
  where
    offset = diagnostic.line - source.bodyLine

report :: Source -> [Diagnostic] -> Report
report source diagnostics =
  Report
    { Report.diagnostics = map (rebase source) others
    , Report.axioms = case announcements of
        [announcement] -> axioms announcement.message
        _ -> Nothing
    }
  where
    (announcements, others) = partition (announces source) diagnostics

unfinished :: Int -> Report
unfinished seconds =
  Report
    { Report.diagnostics =
        [ Diagnostic
            { severity = Diagnostic.Failure
            , line = 1
            , column = 0
            , message = "Lean did not finish within " <> Text.pack (show seconds) <> " seconds."
            }
        ]
    , Report.axioms = Nothing
    }
