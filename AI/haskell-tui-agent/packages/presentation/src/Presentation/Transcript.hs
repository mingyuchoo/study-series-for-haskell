module Presentation.Transcript
  ( Entry (..)
  , Line (..)
  , lines
  , count
  , textWidth
  , fitLeft
  , fitRight
  , sanitize
  , printable
  , wrapPlain
  , entryLines
  , continueAssistant
  ) where

import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Unsafe qualified as Unsafe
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
expandLine line
  | Text.any isControl line = Text.concatMap expand line
  | otherwise = line
  where
    expand character
      | character == '\t' = Text.replicate tabWidth " "
      | isControl character = Text.empty
      | otherwise = Text.singleton character

printable :: Text -> Text
printable text
  | Text.any isControl text = Text.filter (not . isControl) text
  | otherwise = text

sanitize :: Text -> [Text]
sanitize text = map expandLine (Text.split (== '\n') text)

textWidth :: Text -> Int
textWidth = Text.foldl' (\total character -> total + charWidth character) 0

slice :: Int -> Int -> Text -> Text
slice from to text = Unsafe.takeWord8 (to - from) (Unsafe.dropWord8 from text)

fitRight :: Text -> Int -> Text
fitRight text width = Unsafe.takeWord8 (measure 0 (max 0 width)) text
  where
    end = Unsafe.lengthWord8 text
    measure position room
      | position >= end || cells > room = position
      | otherwise = measure (position + delta) (room - cells)
      where
        Unsafe.Iter character delta = Unsafe.iter text position
        cells = charWidth character

fitLeft :: Text -> Int -> Text
fitLeft text width = Unsafe.dropWord8 (measure (Unsafe.lengthWord8 text - 1) (max 0 width) + 1) text
  where
    measure position room
      | position < 0 || cells > room = position
      | otherwise = measure (position + delta) (room - cells)
      where
        Unsafe.Iter character delta = Unsafe.reverseIter text position
        cells = charWidth character

wrapText :: Int -> Text -> [Text]
wrapText requested text = go 0 0 0 (-1) 0
  where
    width = max 1 requested
    end = Unsafe.lengthWord8 text
    go start position used space carried
      | position >= end = [slice start position text]
      | used + cells <= width || position == start =
          if character == ' '
            then go start following (used + cells) position 0
            else go start following (used + cells) space (carried + cells)
      | space < 0 = slice start position text : go position position 0 (-1) 0
      | space + 1 == position =
          Text.dropWhileEnd (== ' ') (slice start position text) : go position position 0 (-1) 0
      | otherwise = slice start space text : go (space + 1) position carried (-1) carried
      where
        Unsafe.Iter character delta = Unsafe.iter text position
        cells = charWidth character
        following = position + delta

wrapPlain :: Int -> Text -> [Text]
wrapPlain width text = concatMap (wrapText width) (sanitize text)

wrap :: Int -> Text -> Attr -> Text -> [Line]
wrap width prefix attr text = zipWith line (prefix : repeat indent) rows
  where
    indent = Text.replicate (textWidth prefix) " "
    available = width - textWidth prefix
    rows = wrapPlain available text
    line lead row = Line {attr, text = lead <> row}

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
