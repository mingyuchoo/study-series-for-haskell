module Presentation.Wrap
  ( charWidth
  , expandLine
  , printable
  , sanitize
  , textWidth
  , slice
  , fitRight
  , fitLeft
  , wrapRanges
  , wrapText
  , wrapPlain
  , cutSpans
  , wrapSpans
  ) where

import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Unsafe qualified as Unsafe
import Graphics.Text.Width (safeWcwidth)
import Presentation.Highlight (Span (..))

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

wrapRanges :: Int -> Text -> [(Int, Int)]
wrapRanges requested text = go 0 0 0 (-1) 0
  where
    width = max 1 requested
    end = Unsafe.lengthWord8 text
    trimmed start finish =
      start + Unsafe.lengthWord8 (Text.dropWhileEnd (== ' ') (slice start finish text))
    go start position used space carried
      | position >= end = [(start, position)]
      | fits && character == ' ' = go start following (used + cells) position 0
      | fits = go start following (used + cells) space (carried + cells)
      | space < 0 = (start, position) : go position position 0 (-1) 0
      | space + 1 == position = (start, trimmed start position) : go position position 0 (-1) 0
      | otherwise = (start, space) : go (space + 1) position carried (-1) carried
      where
        Unsafe.Iter character delta = Unsafe.iter text position
        cells = charWidth character
        following = position + delta
        fits = used + cells <= width || position == start

wrapText :: Int -> Text -> [Text]
wrapText width text = [slice from to text | (from, to) <- wrapRanges width text]

wrapPlain :: Int -> Text -> [Text]
wrapPlain width text = concatMap (wrapText width) (sanitize text)

cutSpans :: [Span] -> (Int, Int) -> [Span]
cutSpans items (from, to) =
  [ Span
      { style = item.style
      , text = slice (max from offset - offset) (min to finish - offset) item.text
      }
  | (offset, item) <- zip offsets items
  , let finish = offset + Unsafe.lengthWord8 item.text
  , max from offset < min to finish
  ]
  where
    offsets = scanl (\total item -> total + Unsafe.lengthWord8 item.text) 0 items

wrapSpans :: Int -> [Span] -> [[Span]]
wrapSpans width items = map (cutSpans items) (wrapRanges width (Text.concat (map (.text) items)))
