module Presentation.Transcript
  ( Entry (..)
  , Segment (..)
  , Line (..)
  , Tail
  , lineText
  , lineFirstUrl
  , urlAtColumn
  , lines
  , linesWith
  , count
  , countWith
  , textWidth
  , fitLeft
  , fitRight
  , sanitize
  , printable
  , wrapPlain
  , entryLines
  , entryLinesWith
  , entryLayout
  , entryLayoutWith
  , continueAssistant
  ) where

import Chat.ReplyFormat (ReplyFormat)
import Data.Maybe (fromMaybe, listToMaybe, mapMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Unsafe qualified as Unsafe
import Graphics.Vty.Attributes (Attr)
import Graphics.Vty.Attributes qualified as Attributes
import Kernel.Provider (Provider)
import Kernel.Provider qualified as Provider
import Presentation.Highlight qualified as Highlight
import Presentation.Syntax qualified as Syntax
import Presentation.Table qualified as Table
import Presentation.Wrap
  ( expandLine
  , fitLeft
  , fitRight
  , printable
  , sanitize
  , slice
  , textWidth
  , wrapPlain
  , wrapRanges
  )
import Prelude hiding (lines)

data Entry
  = User Text
  | Assistant (Maybe Provider) ReplyFormat Text
  | Tool {id :: Text, line :: Text}
  | Notice Text
  | Failure Text
  deriving stock (Eq, Show)

data Segment = Segment
  { attr :: Attr
  , text :: Text
  , url :: Maybe Text
  }
  deriving stock (Eq, Show)

newtype Line = Line
  { segments :: [Segment]
  }
  deriving stock (Eq, Show)

data FastTail = FastTail
  { prefix :: [Segment]
  , attr :: Attr
  , content :: Text
  }
  deriving stock (Eq, Show)

data Tail = Tail
  { mode :: Syntax.Mode
  , state :: Syntax.State
  , source :: Text
  , rows :: Int
  , final :: Maybe FastTail
  }
  deriving stock (Eq, Show)

lineText :: Line -> Text
lineText line = Text.concat (map (.text) line.segments)

lineFirstUrl :: Line -> Maybe Text
lineFirstUrl line = listToMaybe (mapMaybe (.url) line.segments)

urlAtColumn :: Int -> Line -> Maybe Text
urlAtColumn target line = go 0 line.segments
  where
    go offset = \case
      [] -> Nothing
      segment : rest ->
        let width = textWidth segment.text
            finish = offset + width
         in case target >= offset && target < finish of
              True -> segment.url
              False -> go finish rest

segmentsWidth :: [Segment] -> Int
segmentsWidth = sum . map (textWidth . (.text))

cut :: [Segment] -> (Int, Int) -> [Segment]
cut segments (from, to) =
  [ Segment
      { attr = segment.attr
      , text = slice (max from offset - offset) (min to finish - offset) segment.text
      , url = segment.url
      }
  | (offset, segment) <- zip offsets segments
  , let finish = offset + Unsafe.lengthWord8 segment.text
  , max from offset < min to finish
  ]
  where
    offsets = scanl (\total segment -> total + Unsafe.lengthWord8 segment.text) 0 segments

layoutPrefixed :: Int -> [Segment] -> [Segment] -> [Segment] -> [Line]
layoutPrefixed width firstPrefix nextPrefix segments =
  zipWith row (firstPrefix : repeat nextPrefix) ranges
  where
    leadWidth = segmentsWidth firstPrefix
    ranges = wrapRanges (width - leadWidth) (Text.concat (map (.text) segments))
    row lead range = Line (lead <> cut segments range)

layoutSegments :: Int -> Text -> Attr -> [Segment] -> [Line]
layoutSegments width prefix attr = layoutPrefixed width firstLead nextLead
  where
    indent = Text.replicate (textWidth prefix) " "
    firstLead = [plainSegment attr prefix | not (Text.null prefix)]
    nextLead = [plainSegment attr indent | not (Text.null indent)]

wrap :: Int -> Text -> Attr -> Text -> [Line]
wrap width prefix attr text =
  concatMap (layoutSegments width prefix attr . pure . plainSegment attr) (sanitize text)

plainSegment :: Attr -> Text -> Segment
plainSegment attr text = Segment {attr, text, url = Nothing}

blank :: Line
blank = Line []

foreground :: Attributes.Color -> Attr
foreground = Attributes.withForeColor Attributes.defAttr

styled :: Attributes.Color -> Attributes.Style -> Attr
styled color = Attributes.withStyle (foreground color)

overlayAttr :: Attr -> Attr -> Attr
overlayAttr base top = withTopStyle (withTopFore base)
  where
    withTopFore attr = case Attributes.attrForeColor top of
      Attributes.SetTo color -> Attributes.withForeColor attr color
      _ -> attr
    withTopStyle attr = case Attributes.attrStyle top of
      Attributes.SetTo bits -> Attributes.withStyle attr bits
      _ -> attr

styleAttr :: Highlight.Style -> Attr
styleAttr = \case
  Highlight.Plain -> Attributes.defAttr
  Highlight.Heading -> styled Attributes.brightBlue Attributes.bold
  Highlight.Heading1 ->
    styled Attributes.brightBlue Attributes.bold `Attributes.withStyle` Attributes.underline
  Highlight.Heading2 -> styled Attributes.brightBlue Attributes.bold
  Highlight.Heading3 -> styled Attributes.brightCyan Attributes.bold
  Highlight.Marker -> foreground Attributes.brightBlack
  Highlight.Code -> foreground Attributes.green
  Highlight.CodeBlock -> foreground Attributes.green
  Highlight.CodeLang -> styled Attributes.cyan Attributes.italic
  Highlight.Strong -> Attributes.withStyle Attributes.defAttr Attributes.bold
  Highlight.Emphasis -> Attributes.withStyle Attributes.defAttr Attributes.italic
  Highlight.Underline -> Attributes.withStyle Attributes.defAttr Attributes.underline
  Highlight.Strike -> Attributes.withStyle Attributes.defAttr Attributes.strikethrough
  Highlight.Quote -> foreground Attributes.magenta
  Highlight.Bullet -> foreground Attributes.cyan
  Highlight.CheckDone -> foreground Attributes.green
  Highlight.CheckPartial -> foreground Attributes.yellow
  Highlight.Link -> styled Attributes.cyan Attributes.underline
  Highlight.Url -> foreground Attributes.blue
  Highlight.Rule -> foreground Attributes.brightBlack
  Highlight.Meta -> foreground Attributes.brightBlack
  Highlight.Comment -> styled Attributes.brightBlack Attributes.italic
  Highlight.Todo -> styled Attributes.brightRed Attributes.bold
  Highlight.Done -> styled Attributes.green Attributes.bold
  Highlight.TableHeader -> styled Attributes.brightBlue Attributes.bold
  Highlight.TableBorder -> foreground Attributes.brightBlack
  Highlight.LinkTo target inner -> Attributes.withURL (styleAttr inner) target
  Highlight.Combined base overlay -> overlayAttr (styleAttr base) (styleAttr overlay)

mergeSegments :: [Segment] -> [Segment]
mergeSegments = \case
  first : second : rest
    | first.attr == second.attr && first.url == second.url ->
        mergeSegments
          (Segment {attr = first.attr, text = first.text <> second.text, url = first.url} : rest)
  first : rest -> first : mergeSegments rest
  [] -> []

toSegments :: [Highlight.Span] -> [Segment]
toSegments spans =
  mergeSegments
    [ Segment
        { attr = styleAttr item.style
        , text = item.text
        , url = Highlight.urlOf item.style
        }
    | item <- spans
    ]

renderBlock :: Int -> Highlight.Block -> [Line]
renderBlock width = \case
  Highlight.Omit -> []
  Highlight.Wrapped {firstPrefix, nextPrefix, content} ->
    layoutPrefixed width (toSegments firstPrefix) (toSegments nextPrefix) (toSegments content)
  Highlight.RuleLine {prefix, style} ->
    let prefixSegs = toSegments prefix
        room = max 1 (width - segmentsWidth prefixSegs)
     in [Line (prefixSegs <> [plainSegment (styleAttr style) (Text.replicate room "─")])]
  Highlight.FenceOpen {prefix, label} ->
    let prefixSegs = toSegments prefix
        room = max 1 (width - segmentsWidth prefixSegs)
        borderAttr = styleAttr Highlight.Marker
        langAttr = styleAttr Highlight.CodeLang
     in [Line (prefixSegs <> fenceOpenSegments borderAttr langAttr room label)]
  Highlight.FenceClose {prefix} ->
    let prefixSegs = toSegments prefix
        room = max 1 (width - segmentsWidth prefixSegs)
        borderAttr = styleAttr Highlight.Marker
     in [ Line
            (prefixSegs <> [plainSegment borderAttr ("└" <> Text.replicate (room - 1) "─")])
        ]
  Highlight.TableBlock table ->
    [Line (toSegments row) | row <- Table.render width table]

fenceOpenSegments :: Attr -> Attr -> Int -> Text -> [Segment]
fenceOpenSegments borderAttr langAttr room label
  | Text.null label || room <= 4 =
      [plainSegment borderAttr ("┌" <> Text.replicate (room - 1) "─")]
  | otherwise =
      let shown = fitRight label (room - 4)
          trail = max 0 (room - 4 - textWidth shown)
       in [ plainSegment borderAttr "┌─ "
          , plainSegment langAttr shown
          , plainSegment borderAttr (" " <> Text.replicate trail "─")
          ]

lastLine :: [Line] -> Maybe Line
lastLine = foldr (\line later -> Just (fromMaybe line later)) Nothing

fastFromLast :: [Segment] -> Attr -> [Line] -> Maybe FastTail
fastFromLast prefix attr rendered = case lastLine rendered of
  Just (Line segs) ->
    Just
      FastTail
        { prefix
        , attr
        , content = Text.concat (map (.text) (drop (length prefix) segs))
        }
  Nothing -> Nothing

fastTailOf
  :: Syntax.State
  -> [Text]
  -> Text
  -> [Highlight.Block]
  -> [Highlight.Block]
  -> [Line]
  -> Maybe FastTail
fastTailOf anchorState pendingSources lastSource lastBlocks flushedBlocks rendered
  | null pendingSources
  , null flushedBlocks
  , Unsafe.lengthWord8 (expandLine lastSource) > Highlight.maxHighlightBytes
  , [Highlight.Wrapped {firstPrefix, nextPrefix}] <- lastBlocks
  , firstPrefix == nextPrefix =
      fastFromLast (toSegments nextPrefix) (styleAttr (Syntax.baseStyle anchorState)) rendered
  | otherwise = Nothing

assistant :: Int -> Syntax.Mode -> Syntax.State -> Text -> ([Line], Tail)
assistant width mode initial text =
  go initial initial [] [] [] (Text.split (== '\n') text)
  where
    renderBlocks = concatMap (renderBlock width)

    go anchorState state pendingSources committedChunks tailChunks = \case
      [] ->
        ( []
        , Tail {mode, state = initial, source = Text.empty, rows = 0, final = Nothing}
        )
      [lastSource] ->
        let (afterLast, lastBlocks) = Syntax.step mode state (expandLine lastSource)
            flushedBlocks = Syntax.flush mode afterLast
            lastRendered = renderBlocks (lastBlocks <> flushedBlocks)
            allTailLines = concat (reverse (lastRendered : tailChunks))
            tailSource = Text.intercalate "\n" (reverse (lastSource : pendingSources))
            fast =
              fastTailOf
                anchorState
                pendingSources
                lastSource
                lastBlocks
                flushedBlocks
                lastRendered
         in ( concat (reverse committedChunks) <> allTailLines
            , Tail
                { mode
                , state = anchorState
                , source = tailSource
                , rows = length allTailLines
                , final = fast
                }
            )
      current : rest ->
        let (next, blocks) = Syntax.step mode state (expandLine current)
            rendered = renderBlocks blocks
         in case Syntax.isPending next of
              True ->
                go
                  anchorState
                  next
                  (current : pendingSources)
                  committedChunks
                  (rendered : tailChunks)
                  rest
              False ->
                go
                  next
                  next
                  []
                  (rendered : tailChunks <> committedChunks)
                  []
                  rest

roleDivider :: Int -> Text -> Attr -> Attr -> Line
roleDivider width label labelAttr ruleAttr
  | width <= 4 = Line [plainSegment labelAttr (fitRight label width)]
  | otherwise =
      let shown = fitRight label (width - 4)
          trail = max 0 (width - 4 - textWidth shown)
       in Line
            [ plainSegment ruleAttr "── "
            , plainSegment labelAttr shown
            , plainSegment ruleAttr (" " <> Text.replicate trail "─")
            ]

userLines :: Int -> Text -> [Line]
userLines width text =
  blank
    : roleDivider width "You" barAttr (foreground Attributes.cyan)
    : concatMap renderLine (sanitize text)
  where
    barAttr = styled Attributes.brightCyan Attributes.bold
    textAttr = Attributes.withStyle Attributes.defAttr Attributes.bold
    lead = [plainSegment barAttr "┃ "]
    renderLine line = layoutPrefixed width lead lead [plainSegment textAttr line]

assistantHeader :: Int -> Maybe Provider -> [Line]
assistantHeader width = \case
  Nothing -> []
  Just provider ->
    [ blank
    , roleDivider
        width
        (Provider.displayName provider)
        (styled Attributes.brightGreen Attributes.bold)
        (foreground Attributes.brightBlack)
    ]

entryLayoutWith :: Syntax.Mode -> Int -> Entry -> ([Line], Maybe Tail)
entryLayoutWith mode width = \case
  User text -> (userLines width text, Nothing)
  Assistant speaker format text ->
    let (body, tail_) = assistant width mode (Syntax.start format) text
     in (assistantHeader width speaker <> body, Just tail_)
  Tool {line} -> (wrap width "  " (foreground Attributes.brightBlack) line, Nothing)
  Notice text -> (wrap width "" (foreground Attributes.yellow) text, Nothing)
  Failure text -> (wrap width "" (foreground Attributes.brightRed) text, Nothing)

entryLayout :: Int -> Entry -> ([Line], Maybe Tail)
entryLayout = entryLayoutWith Syntax.Rendered

entryLinesWith :: Syntax.Mode -> Int -> Entry -> [Line]
entryLinesWith mode width = fst . entryLayoutWith mode width

entryLines :: Int -> Entry -> [Line]
entryLines = entryLinesWith Syntax.Rendered

linesWith :: Syntax.Mode -> [Entry] -> Int -> Int -> [Line]
linesWith mode entries width limit = drop (length collected - limit) collected
  where
    collected = collect [] 0 entries
    collect gathered total = \case
      [] -> gathered
      _ | total >= limit -> gathered
      entry : older ->
        let block = entryLinesWith mode width entry
         in collect (block <> gathered) (total + length block) older

lines :: [Entry] -> Int -> Int -> [Line]
lines = linesWith Syntax.Rendered

countWith :: Syntax.Mode -> [Entry] -> Int -> Int
countWith mode entries width = sum (map (length . entryLinesWith mode width) entries)

count :: [Entry] -> Int -> Int
count = countWith Syntax.Rendered

continueAssistant :: Int -> Tail -> Text -> (Int, [Line], Tail)
continueAssistant width tail_ delta = case tail_.final of
  Just FastTail {prefix, attr, content}
    | not (Text.any (== '\n') delta) ->
        let rendered =
              layoutPrefixed
                width
                prefix
                prefix
                [plainSegment attr (content <> expandLine delta)]
         in ( 1
            , rendered
            , tail_
                { source = tail_.source <> delta
                , rows = tail_.rows - 1 + length rendered
                , final = fastFromLast prefix attr rendered
                }
            )
  _ ->
    let (rendered, next) = assistant width tail_.mode tail_.state (tail_.source <> delta)
     in (tail_.rows, rendered, next)
