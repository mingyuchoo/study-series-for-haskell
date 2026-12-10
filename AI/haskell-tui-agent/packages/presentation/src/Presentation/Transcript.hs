module Presentation.Transcript
  ( Entry (..)
  , Segment (..)
  , LineTag (..)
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
  , applyCodeFolds
  , collapsedAssistant
  , codeBlockAround
  ) where

import Chat.ReplyFormat (ReplyFormat)
import Data.IntSet (IntSet)
import Data.IntSet qualified as IntSet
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
  | HistoryItem {index :: Int, prompt :: Text}
  | SessionItem {sessionId :: Text, current :: Bool, label :: Text}
  deriving stock (Eq, Show)

data Segment = Segment
  { attr :: Attr
  , text :: Text
  , url :: Maybe Text
  }
  deriving stock (Eq, Show)

data LineTag
  = PlainLine
  | HistoryLine Text
  | SessionLine Text
  | CodeOpen {label :: Text}
  | CodeBodyFirst
  | CodeBodyCont
  | CodeClose
  | CodeFolded {blockIndex :: Int, codeText :: Text}
  | CollapsedBlock
  deriving stock (Eq, Show)

data Line = Line
  { segments :: [Segment]
  , tag :: LineTag
  }
  deriving stock (Eq, Show)

data FastTail = FastTail
  { prefix :: [Segment]
  , attr :: Attr
  , content :: Text
  , tag :: LineTag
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

plainLine :: [Segment] -> Line
plainLine segments = Line {segments, tag = PlainLine}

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

layoutPrefixedTagged
  :: LineTag -> LineTag -> Int -> [Segment] -> [Segment] -> [Segment] -> [Line]
layoutPrefixedTagged firstTag nextTag width firstPrefix nextPrefix segments =
  zipWith3 row (firstTag : repeat nextTag) (firstPrefix : repeat nextPrefix) ranges
  where
    leadWidth = segmentsWidth firstPrefix
    ranges = wrapRanges (width - leadWidth) (Text.concat (map (.text) segments))
    row tag lead range = Line {segments = lead <> cut segments range, tag}

layoutPrefixed :: Int -> [Segment] -> [Segment] -> [Segment] -> [Line]
layoutPrefixed = layoutPrefixedTagged PlainLine PlainLine

wrapWithTag :: LineTag -> Int -> Text -> Attr -> Text -> [Line]
wrapWithTag tag width prefix attr text =
  concatMap
    (layoutPrefixedTagged tag tag width firstLead nextLead . pure . plainSegment attr)
    (sanitize text)
  where
    indent = Text.replicate (textWidth prefix) " "
    firstLead = [plainSegment attr prefix | not (Text.null prefix)]
    nextLead = [plainSegment attr indent | not (Text.null indent)]

wrap :: Int -> Text -> Attr -> Text -> [Line]
wrap = wrapWithTag PlainLine

plainSegment :: Attr -> Text -> Segment
plainSegment attr text = Segment {attr, text, url = Nothing}

blank :: Line
blank = plainLine []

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
     in [plainLine (prefixSegs <> [plainSegment (styleAttr style) (Text.replicate room "─")])]
  Highlight.FenceOpen {prefix, label} ->
    let prefixSegs = toSegments prefix
        room = max 1 (width - segmentsWidth prefixSegs)
        borderAttr = styleAttr Highlight.Marker
        langAttr = styleAttr Highlight.CodeLang
     in [ Line
            { segments = prefixSegs <> fenceOpenSegments borderAttr langAttr room label
            , tag = CodeOpen {label}
            }
        ]
  Highlight.CodeLine {prefix, raw} ->
    let prefixSegs = toSegments prefix
        codeSegs = toSegments (Highlight.spans Highlight.CodeBlock raw)
     in layoutPrefixedTagged CodeBodyFirst CodeBodyCont width prefixSegs prefixSegs codeSegs
  Highlight.FenceClose {prefix} ->
    let prefixSegs = toSegments prefix
        room = max 1 (width - segmentsWidth prefixSegs)
        borderAttr = styleAttr Highlight.Marker
     in [ Line
            { segments =
                prefixSegs <> [plainSegment borderAttr ("└" <> Text.replicate (room - 1) "─")]
            , tag = CodeClose
            }
        ]
  Highlight.TableBlock table ->
    [plainLine (toSegments row) | row <- Table.render width table]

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
  Just Line {segments, tag} ->
    Just
      FastTail
        { prefix
        , attr
        , content = Text.concat (map (.text) (drop (length prefix) segments))
        , tag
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
  , Unsafe.lengthWord8 (expandLine lastSource) > Highlight.maxHighlightBytes =
      case lastBlocks of
        [Highlight.Wrapped {firstPrefix, nextPrefix}]
          | firstPrefix == nextPrefix ->
              fastFromLast (toSegments nextPrefix) (styleAttr (Syntax.baseStyle anchorState)) rendered
        [Highlight.CodeLine {prefix}] ->
          fastFromLast (toSegments prefix) (styleAttr (Syntax.baseStyle anchorState)) rendered
        _ -> Nothing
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
  | width <= 4 = plainLine [plainSegment labelAttr (fitRight label width)]
  | otherwise =
      let shown = fitRight label (width - 4)
          trail = max 0 (width - 4 - textWidth shown)
       in plainLine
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

collapsedAssistant :: Int -> Maybe Provider -> Int -> [Line]
collapsedAssistant width speaker bodyLines =
  [ blank
  , Line
      { segments =
          [ plainSegment (styled Attributes.brightCyan Attributes.bold) "▸ "
          , plainSegment (styled Attributes.brightGreen Attributes.bold) label
          , plainSegment
              (foreground Attributes.brightBlack)
              (" " <> Text.replicate trail "─")
          ]
      , tag = CollapsedBlock
      }
  ]
  where
    who = maybe "Assistant" Provider.displayName speaker
    summary =
      who <> " · " <> Text.pack (show bodyLines) <> " lines folded (Tab: expand · c: copy)"
    label = fitRight summary (max 1 (width - 3))
    trail = max 0 (width - 3 - textWidth label)

stripCodeBar :: Text -> Text
stripCodeBar text = fromMaybe text (Text.stripPrefix "│ " text)

extractLogicalCode :: [Line] -> [Text]
extractLogicalCode = reverse . foldl stepLine []
  where
    stepLine acc line = case line.tag of
      CodeBodyFirst -> stripCodeBar (lineText line) : acc
      CodeBodyCont -> case acc of
        latest : earlier -> (latest <> stripCodeBar (lineText line)) : earlier
        [] -> [stripCodeBar (lineText line)]
      _ -> acc

foldedCodeLine :: Int -> Int -> Text -> [Text] -> Line
foldedCodeLine width blockIndex label logicalLines =
  Line
    { segments =
        [ plainSegment (styled Attributes.brightCyan Attributes.bold) "▸ "
        , plainSegment (foreground Attributes.brightBlack) "┌─ "
        , plainSegment (styleAttr Highlight.CodeLang) shown
        , plainSegment (foreground Attributes.brightBlack) (" " <> Text.replicate trail "─")
        ]
    , tag = CodeFolded {blockIndex, codeText = Text.intercalate "\n" logicalLines}
    }
  where
    lang
      | Text.null label = "code"
      | otherwise = label
    summary =
      lang
        <> " · "
        <> Text.pack (show (length logicalLines))
        <> " lines (Tab: expand · c: copy)"
    shown = fitRight summary (max 1 (width - 6))
    trail = max 0 (width - 6 - textWidth shown)

isCodeBodyTag :: LineTag -> Bool
isCodeBodyTag = \case
  CodeBodyFirst -> True
  CodeBodyCont -> True
  _ -> False

splitCodeBlock :: [Line] -> ([Line], [Line])
splitCodeBlock items = case rest of
  closer@Line {tag = CodeClose} : after -> (body <> [closer], after)
  _ -> (body, rest)
  where
    (body, rest) = span (isCodeBodyTag . (.tag)) items

applyCodeFolds :: Int -> IntSet -> [Line] -> [Line]
applyCodeFolds width folded = go 0
  where
    go _ [] = []
    go blockIndex (line : rest) = case line.tag of
      CodeOpen {label} ->
        let (inside, after) = splitCodeBlock rest
            logical = extractLogicalCode inside
            emitted
              | IntSet.member blockIndex folded =
                  [foldedCodeLine width blockIndex label logical]
              | otherwise = line : inside
         in emitted <> go (blockIndex + 1) after
      _ -> line : go blockIndex rest

codeBlockAround :: Int -> [Line] -> Maybe (Int, Int, Text)
codeBlockAround targetIndex = go 0 0
  where
    go _ _ [] = Nothing
    go pos blockIndex (line : rest) = case line.tag of
      CodeFolded {blockIndex = foldedIdx, codeText}
        | pos == targetIndex -> Just (foldedIdx, pos, codeText)
        | otherwise -> go (pos + 1) (blockIndex + 1) rest
      CodeOpen {} ->
        let (inside, after) = splitCodeBlock rest
            blockLen = 1 + length inside
            endPos = pos + blockLen
         in case targetIndex >= pos && targetIndex < endPos of
              True -> Just (blockIndex, pos, Text.intercalate "\n" (extractLogicalCode inside))
              False -> go endPos (blockIndex + 1) after
      _ -> go (pos + 1) blockIndex rest

entryLayoutWith :: Syntax.Mode -> Int -> Entry -> ([Line], Maybe Tail)
entryLayoutWith mode width = \case
  User text -> (userLines width text, Nothing)
  Assistant speaker format text ->
    let (body, tail_) = assistant width mode (Syntax.start format) text
     in (assistantHeader width speaker <> body, Just tail_)
  Tool {line} -> (wrap width "  " (foreground Attributes.brightBlack) line, Nothing)
  Notice text -> (wrap width "" (foreground Attributes.yellow) text, Nothing)
  Failure text -> (wrap width "" (foreground Attributes.brightRed) text, Nothing)
  HistoryItem {index, prompt} ->
    let prefix = "  [" <> Text.pack (show index) <> "] "
        preview = Text.map (\c -> case c of '\n' -> ' '; '\r' -> ' '; '\t' -> ' '; _ -> c) prompt
     in ( wrapWithTag (HistoryLine prompt) width prefix (foreground Attributes.cyan) preview
        , Nothing
        )
  SessionItem {sessionId, current, label} ->
    let attr
          | current = styled Attributes.brightGreen Attributes.bold
          | otherwise = foreground Attributes.yellow
     in (wrapWithTag (SessionLine sessionId) width "" attr label, Nothing)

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
  Just FastTail {prefix, attr, content, tag}
    | not (Text.any (== '\n') delta) ->
        let nextTag = case tag of
              CodeBodyFirst -> CodeBodyCont
              other -> other
            rendered =
              layoutPrefixedTagged
                tag
                nextTag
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
