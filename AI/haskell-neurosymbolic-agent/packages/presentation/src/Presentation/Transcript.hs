module Presentation.Transcript
  ( Entry (..)
  , Segment (..)
  , Line (..)
  , Tail
  , lineText
  , lines
  , count
  , textWidth
  , fitLeft
  , fitRight
  , sanitize
  , printable
  , wrapPlain
  , wrapSegments
  , entryLines
  , entryLayout
  , continueAssistant
  ) where

import Chat.ReplyFormat (ReplyFormat)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Unsafe qualified as Unsafe
import Graphics.Text.Width (safeWcwidth)
import Graphics.Vty.Attributes (Attr)
import Graphics.Vty.Attributes qualified as Attributes
import Presentation.Highlight qualified as Highlight
import Presentation.Syntax qualified as Syntax
import Prelude hiding (lines)

data Entry
  = User Text
  | Assistant ReplyFormat Text
  | Tool {id :: Text, line :: Text}
  | Notice Text
  | Failure Text
  | Verified Text
  | Refuted Text
  deriving stock (Eq, Show)

data Segment = Segment
  { attr :: Attr
  , text :: Text
  }
  deriving stock (Eq, Show)

newtype Line = Line
  { segments :: [Segment]
  }
  deriving stock (Eq, Show)

data Tail = Tail
  { opening :: Bool
  , state :: Syntax.State
  , source :: Text
  , rows :: Int
  , final :: Maybe Line
  }
  deriving stock (Eq, Show)

lineText :: Line -> Text
lineText line = Text.concat (map (.text) line.segments)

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

cut :: [Segment] -> (Int, Int) -> [Segment]
cut segments (from, to) =
  [ Segment
      { attr = segment.attr
      , text = slice (max from offset - offset) (min to finish - offset) segment.text
      }
  | (offset, segment) <- zip offsets segments
  , let finish = offset + Unsafe.lengthWord8 segment.text
  , max from offset < min to finish
  ]
  where
    offsets = scanl (\total segment -> total + Unsafe.lengthWord8 segment.text) 0 segments

layoutSegments :: Int -> Text -> Attr -> [Segment] -> [Line]
layoutSegments width prefix attr segments = zipWith row (prefix : repeat indent) ranges
  where
    indent = Text.replicate (textWidth prefix) " "
    ranges = wrapRanges (width - textWidth prefix) (Text.concat (map (.text) segments))
    row lead range =
      Line ([Segment {attr, text = lead} | not (Text.null lead)] <> cut segments range)

wrapSegments :: Int -> [Segment] -> [Line]
wrapSegments width = layoutSegments width Text.empty Attributes.defAttr

wrap :: Int -> Text -> Attr -> Text -> [Line]
wrap width prefix attr text =
  concatMap (layoutSegments width prefix attr . pure . Segment attr) (sanitize text)

blank :: Line
blank = Line []

foreground :: Attributes.Color -> Attr
foreground = Attributes.withForeColor Attributes.defAttr

styled :: Attributes.Color -> Attributes.Style -> Attr
styled color = Attributes.withStyle (foreground color)

styleAttr :: Highlight.Style -> Attr
styleAttr = \case
  Highlight.Plain -> Attributes.defAttr
  Highlight.Heading -> styled Attributes.brightBlue Attributes.bold
  Highlight.Marker -> foreground Attributes.brightBlack
  Highlight.Code -> foreground Attributes.green
  Highlight.CodeBlock -> foreground Attributes.green
  Highlight.Strong -> Attributes.withStyle Attributes.defAttr Attributes.bold
  Highlight.Emphasis -> Attributes.withStyle Attributes.defAttr Attributes.italic
  Highlight.Underline -> Attributes.withStyle Attributes.defAttr Attributes.underline
  Highlight.Strike -> Attributes.withStyle Attributes.defAttr Attributes.strikethrough
  Highlight.Quote -> foreground Attributes.magenta
  Highlight.Bullet -> foreground Attributes.cyan
  Highlight.Link -> styled Attributes.cyan Attributes.underline
  Highlight.Url -> foreground Attributes.blue
  Highlight.Rule -> foreground Attributes.brightBlack
  Highlight.Meta -> foreground Attributes.brightBlack
  Highlight.Comment -> styled Attributes.brightBlack Attributes.italic
  Highlight.Todo -> styled Attributes.brightRed Attributes.bold
  Highlight.Done -> styled Attributes.green Attributes.bold

assistantMarker :: Text
assistantMarker = "● "

toolMarker :: Text
toolMarker = "  └ "

markerAttr :: Attr
markerAttr = foreground Attributes.brightMagenta

margin :: Bool -> Text
margin opening
  | opening = assistantMarker
  | otherwise = Text.replicate (textWidth assistantMarker) " "

highlighted :: Int -> Bool -> Syntax.State -> Text -> (Syntax.State, [Line])
highlighted width opening state source =
  (next, layoutSegments width (margin opening) markerAttr segments)
  where
    (next, spans) = Syntax.highlight state (expandLine source)
    segments = [Segment {attr = styleAttr span_.style, text = span_.text} | span_ <- spans]

assistant :: Int -> Bool -> Syntax.State -> Text -> ([Line], Tail)
assistant width first initial text = go first initial (Text.split (== '\n') text)
  where
    go opening state = \case
      [] -> ([], Tail {opening, state, source = Text.empty, rows = 0, final = Nothing})
      [source] ->
        let rendered = snd (highlighted width opening state source)
            final
              | Unsafe.lengthWord8 (expandLine source) > Highlight.maxHighlightBytes =
                  lastLine rendered
              | otherwise = Nothing
         in (rendered, Tail {opening, state, source, rows = length rendered, final})
      source : rest ->
        let (next, rendered) = highlighted width opening state source
            (later, tail_) = go False next rest
         in (rendered <> later, tail_)

entryLayout :: Int -> Entry -> ([Line], Maybe Tail)
entryLayout width = \case
  User text ->
    ( blank
        : wrap
          width
          "› "
          (foreground Attributes.brightCyan `Attributes.withStyle` Attributes.bold)
          text
    , Nothing
    )
  Assistant format text -> (blank : rows, Just tail_)
    where
      (rows, tail_) = assistant width True (Syntax.start format) text
  Tool {line} -> (wrap width toolMarker (foreground Attributes.brightBlack) line, Nothing)
  Notice text -> (wrap width "" (foreground Attributes.yellow) text, Nothing)
  Failure text -> (wrap width "" (foreground Attributes.brightRed) text, Nothing)
  Verified text ->
    ( wrap
        width
        ""
        (foreground Attributes.brightGreen `Attributes.withStyle` Attributes.bold)
        text
    , Nothing
    )
  Refuted text ->
    ( wrap
        width
        ""
        (foreground Attributes.brightYellow `Attributes.withStyle` Attributes.bold)
        text
    , Nothing
    )

entryLines :: Int -> Entry -> [Line]
entryLines width = fst . entryLayout width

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

lastLine :: [Line] -> Maybe Line
lastLine = foldr (\line later -> Just (fromMaybe line later)) Nothing

continueAssistant :: Int -> Tail -> Text -> (Int, [Line], Tail)
continueAssistant width tail_ delta = case tail_.final of
  Just Line {segments = edge : written}
    | not (Text.any (== '\n') delta) ->
        let attr = styleAttr (Syntax.baseStyle tail_.state)
            text = Text.concat (map (.text) written) <> expandLine delta
            rendered = layoutSegments width edge.text edge.attr [Segment {attr, text}]
         in ( 1
            , rendered
            , tail_
                { source = tail_.source <> delta
                , rows = tail_.rows - 1 + length rendered
                , final = lastLine rendered
                }
            )
  _ ->
    let (rendered, next) = assistant width tail_.opening tail_.state (tail_.source <> delta)
     in (tail_.rows, rendered, next)
