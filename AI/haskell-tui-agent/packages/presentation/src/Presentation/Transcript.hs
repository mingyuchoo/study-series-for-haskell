module Presentation.Transcript
  ( Entry (..)
  , Line (..)
  , lines
  , count
  , textWidth
  , fitLeft
  , fitRight
  , sanitize
  , entryLines
  , continueAssistant
  ) where

import Data.Text (Text)
import Data.Text qualified as Text
import Graphics.Text.Width (safeWcwidth)
import Graphics.Vty.Attributes (Attr)
import Graphics.Vty.Attributes qualified as Attributes
import Prelude hiding (lines)

data Entry
  = User Text
  | Assistant Text
  | Tool {id :: Text, line :: Text}
  | Notice Text
  | Failure Text
  deriving stock (Eq, Show)

data Line = Line
  { attr :: Attr
  , text :: Text
  }
  deriving stock (Eq, Show)

isControl :: Char -> Bool
isControl character = character < ' ' || (character >= '\DEL' && character < '\xa0')

charWidth :: Char -> Int
charWidth character
  | character >= ' ' && character < '\DEL' = 1
  | otherwise = max 0 (safeWcwidth character)

tabWidth :: Int
tabWidth = 4

expandLine :: Text -> Text
expandLine = Text.concatMap expand
  where
    expand character
      | character == '\t' = Text.replicate tabWidth " "
      | isControl character = Text.empty
      | otherwise = Text.singleton character

sanitize :: Text -> [Text]
sanitize text = map expandLine (Text.split (== '\n') text)

rowWidth :: [Char] -> Int
rowWidth = sum . map charWidth

textWidth :: Text -> Int
textWidth = rowWidth . Text.unpack

takeWidth :: Int -> [Char] -> [Char]
takeWidth width = \case
  character : rest
    | charWidth character <= width ->
        character : takeWidth (width - charWidth character) rest
  _ -> []

fitRight :: Text -> Int -> Text
fitRight text width = Text.pack (takeWidth (max 0 width) (Text.unpack text))

fitLeft :: Text -> Int -> Text
fitLeft text width =
  Text.pack (reverse (takeWidth (max 0 width) (reverse (Text.unpack text))))

splitAtLastSpace :: [Char] -> Maybe ([Char], [Char])
splitAtLastSpace = \case
  ' ' : rest -> Just (reverse (dropWhile (== ' ') rest), [])
  row -> search [] row
  where
    search seen = \case
      [] -> Nothing
      ' ' : rest | not (null seen) -> Just (reverse rest, seen)
      character : rest -> search (character : seen) rest

wrapChars :: Int -> [Char] -> [[Char]]
wrapChars requested = go [] [] 0
  where
    width = max 1 requested
    go rows row _ [] = reverse (reverse row : rows)
    go rows row used pending@(character : rest)
      | used + cells <= width || null row = go rows (character : row) (used + cells) rest
      | otherwise = case splitAtLastSpace row of
          Just (kept, carried) -> go (kept : rows) (reverse carried) (rowWidth carried) pending
          Nothing -> go (reverse row : rows) [] 0 pending
      where
        cells = charWidth character

wrap :: Int -> Text -> Attr -> Text -> [Line]
wrap width prefix attr text = zipWith line (prefix : repeat indent) rows
  where
    indent = Text.replicate (textWidth prefix) " "
    available = width - textWidth prefix
    rows = concatMap (wrapChars available . Text.unpack) (sanitize text)
    line lead row = Line {attr, text = lead <> Text.pack row}

blank :: Line
blank = Line {attr = Attributes.defAttr, text = ""}

foreground :: Attributes.Color -> Attr
foreground = Attributes.withForeColor Attributes.defAttr

assistantAttr :: Attr
assistantAttr = Attributes.defAttr

entryLines :: Int -> Entry -> [Line]
entryLines width = \case
  User text ->
    blank
      : wrap
        width
        "› "
        (foreground Attributes.brightCyan `Attributes.withStyle` Attributes.bold)
        text
  Assistant text -> wrap width "" assistantAttr text
  Tool {line} -> wrap width "  " (foreground Attributes.brightBlack) line
  Notice text -> wrap width "" (foreground Attributes.yellow) text
  Failure text -> wrap width "" (foreground Attributes.brightRed) text

lines :: [Entry] -> Int -> Int -> [Line]
lines entries width limit = drop (length collected - limit) collected
  where
    collected = collect [] 0 entries
    collect gathered total = \case
      [] -> gathered
      _ | total >= limit -> gathered
      entry : older ->
        let block = entryLines width entry
         in collect (block <> gathered) (total + length block) older

count :: [Entry] -> Int -> Int
count entries width = sum (map (length . entryLines width) entries)

continueAssistant :: Int -> Line -> Text -> [Line]
continueAssistant width final delta = wrap width "" assistantAttr (final.text <> delta)
