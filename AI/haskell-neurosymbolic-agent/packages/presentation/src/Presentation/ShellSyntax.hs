module Presentation.ShellSyntax
  ( Mark (..)
  , command
  , hunk
  , output
  ) where

import Data.Char (isAlpha, isDigit, isSpace, isUpper)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Graphics.Vty.Attributes (Attr)
import Graphics.Vty.Attributes qualified as Attributes
import Presentation.Transcript (Segment (Segment))

data Mark
  = Changes
  | Ordinary
  deriving stock (Eq, Show)

foreground :: Attributes.Color -> Attr
foreground = Attributes.withForeColor Attributes.defAttr

programAttr :: Attr
programAttr = Attributes.defAttr `Attributes.withStyle` Attributes.bold

optionAttr :: Attr
optionAttr = foreground Attributes.yellow

stringAttr :: Attr
stringAttr = foreground Attributes.green

variableAttr :: Attr
variableAttr = foreground Attributes.cyan

operatorAttr :: Attr
operatorAttr = foreground Attributes.brightMagenta

operatorCharacters :: [Char]
operatorCharacters = "|&;<>()"

chaining :: Text -> Bool
chaining operator = not (Text.any (\character -> character == '<' || character == '>') operator)

word :: Bool -> Text -> Attr
word leading written
  | "$" `Text.isPrefixOf` written = variableAttr
  | leading && assignment = variableAttr
  | leading = programAttr
  | "-" `Text.isPrefixOf` written = optionAttr
  | otherwise = Attributes.defAttr
  where
    assignment = Text.any (== '=') written && not ("=" `Text.isPrefixOf` written)

quoted :: Char -> Text -> (Text, Text)
quoted quote source = (Text.cons quote inside <> Text.take 1 rest, Text.drop 1 rest)
  where
    (inside, rest) = Text.break (== quote) source

tokens :: Bool -> Text -> [Segment]
tokens leading source = case Text.uncons source of
  Nothing -> []
  Just (character, rest)
    | isSpace character ->
        let (spaces, following) = Text.span isSpace source
         in Segment Attributes.defAttr spaces : tokens leading following
    | character == '\'' || character == '"' ->
        let (string, following) = quoted character rest
         in Segment stringAttr string : tokens False following
    | character `elem` operatorCharacters ->
        let (operator, following) = Text.span (`elem` operatorCharacters) source
         in Segment operatorAttr operator : tokens (chaining operator) following
    | otherwise ->
        let (written, following) = Text.break boundary source
         in Segment (word leading written) written : tokens (leading && assigns written) following
  where
    boundary character =
      isSpace character
        || character == '\''
        || character == '"'
        || character `elem` operatorCharacters
    assigns written =
      Text.any (== '=') written
        && not ("=" `Text.isPrefixOf` written)
        && not ("-" `Text.isPrefixOf` written)

command :: Text -> [Segment]
command = tokens True

hunk :: Text -> Bool
hunk = Text.isPrefixOf "@@ "

errorAttr :: Attr
errorAttr = foreground Attributes.red

warningAttr :: Attr
warningAttr = foreground Attributes.yellow

addedAttr :: Attr
addedAttr = foreground Attributes.green

hunkAttr :: Attr
hunkAttr = foreground Attributes.cyan

locationAttr :: Attr
locationAttr = Attributes.defAttr `Attributes.withStyle` Attributes.bold

changes :: Text -> Maybe Attr
changes written
  | hunk written = Just hunkAttr
  | "+++" `Text.isPrefixOf` written || "---" `Text.isPrefixOf` written = Just locationAttr
  | "+" `Text.isPrefixOf` written = Just addedAttr
  | "-" `Text.isPrefixOf` written = Just errorAttr
  | otherwise = Nothing

shouted :: Text -> [Text]
shouted written =
  [ token
  | token <- Text.split (not . isAlpha) written
  , not (Text.null token)
  , Text.all isUpper token
  ]

severity :: Text -> Maybe Attr
severity written
  | any (`Text.isInfixOf` lowered) ["error:", "error[", "fatal:", "failed:"] =
      Just errorAttr
  | any (`elem` loud) ["ERROR", "FAIL", "FAILED", "FATAL"] = Just errorAttr
  | any (`Text.isInfixOf` lowered) ["warning:", "warning["] = Just warningAttr
  | any (`elem` loud) ["WARN", "WARNING"] = Just warningAttr
  | otherwise = Nothing
  where
    lowered = Text.toLower written
    loud = shouted written

numbered :: Text -> Maybe Text
numbered source = case Text.span isDigit source of
  (digits, rest)
    | not (Text.null digits) && ":" `Text.isPrefixOf` rest -> Just (digits <> ":")
  _ -> Nothing

location :: Text -> Maybe (Text, Text)
location written
  | Text.null path || Text.any isSpace path || Text.all isDigit path = Nothing
  | otherwise = do
      after <- Text.stripPrefix ":" rest
      line <- numbered after
      let beyond = Text.drop (Text.length line) after
          column = fromMaybe Text.empty (numbered beyond)
          prefix = path <> ":" <> line <> column
      Just (prefix, Text.drop (Text.length prefix) written)
  where
    (path, rest) = Text.break (== ':') written

output :: Mark -> Text -> [Segment]
output mark written = case (mark, changes written) of
  (Changes, Just attr) -> [Segment attr written]
  _ -> case location written of
    Just (prefix, rest) -> Segment (bolded tone) prefix : [Segment tone rest | not (Text.null rest)]
    Nothing -> [Segment tone written | not (Text.null written)]
  where
    tone = fromMaybe Attributes.defAttr (severity written)
    bolded attr = attr `Attributes.withStyle` Attributes.bold
