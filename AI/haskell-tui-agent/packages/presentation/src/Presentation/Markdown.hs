module Presentation.Markdown
  ( Style (..)
  , Span (..)
  , State
  , start
  , maxHighlightBytes
  , baseStyle
  , isPending
  , highlight
  , step
  , flush
  ) where

import Control.Monad (guard)
import Data.Char (isPunctuation, isSpace, isSymbol)
import Data.Maybe (isNothing)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Unsafe (lengthWord8)
import Presentation.Highlight
  ( Alignment (..)
  , Block (..)
  , Mode (..)
  , Span (..)
  , Style (..)
  , Table (..)
  , TableRow (..)
  , angleUrl
  , bareUrl
  , bullet
  , bulletGlyph
  , combine
  , isWordCharacter
  , limited
  , maxHighlightBytes
  , maxTableRows
  , merge
  , plainRun
  , prefixBlock
  , spans
  , startsUrl
  )

data State
  = Prose
  | Fenced Char Int
  | TableCandidate Text [Text]
  | TableBody [Alignment] [[Span]] [[[Span]]] Int
  deriving stock (Eq, Show)

start :: State
start = Prose

baseStyle :: State -> Style
baseStyle = \case
  Fenced _ _ -> CodeBlock
  _ -> Plain

isPending :: State -> Bool
isPending = \case
  TableCandidate {} -> True
  TableBody {} -> True
  _ -> False

highlight :: State -> Text -> (State, [Span])
highlight = limited baseStyle structured

step :: Mode -> State -> Text -> (State, [Block])
step mode state line = case mode of
  Raw ->
    let (next, result) = highlight (rawState state) line
     in (next, [Wrapped {firstPrefix = [], nextPrefix = [], content = result}])
  Rendered -> stepRendered state line

flush :: Mode -> State -> [Block]
flush mode state = case mode of
  Raw -> []
  Rendered -> case state of
    TableCandidate rawLine _ -> [renderBlock Plain rawLine]
    TableBody alignments header revBody _ -> [makeTable alignments header revBody]
    _ -> []

rawState :: State -> State
rawState = \case
  fenced@(Fenced _ _) -> fenced
  _ -> Prose

structured :: State -> Text -> (State, [Span])
structured state line = case state of
  Fenced fence size
    | Just (character, run, rest) <- fenceOf line
    , character == fence
    , run >= size
    , Text.all isSpace rest ->
        (Prose, spans Marker line)
    | otherwise -> (state, spans CodeBlock line)
  _ -> case fenceOf line of
    Just (character, run, _) -> (Fenced character run, spans Marker line)
    Nothing -> (Prose, merge (rawBlock Plain line))

stepRendered :: State -> Text -> (State, [Block])
stepRendered state line = case state of
  Fenced fence size
    | lengthWord8 line > maxHighlightBytes -> (state, [codeBody line])
    | Just (character, run, rest) <- fenceOf line
    , character == fence
    , run >= size
    , Text.all isSpace rest ->
        (Prose, [FenceClose {prefix = []}])
    | otherwise -> (state, [codeBody line])
  TableCandidate rawLine headerCells
    | lengthWord8 line <= maxHighlightBytes
    , Just alignments <- delimiterRow line
    , length alignments == length headerCells ->
        (TableBody alignments (map (renderInline Plain) headerCells) [] 1, [])
    | otherwise ->
        let (next, blocks) = stepRendered Prose line
         in (next, renderBlock Plain rawLine : blocks)
  TableBody alignments header revBody count
    | count < maxTableRows
    , lengthWord8 line <= maxHighlightBytes
    , isTableCandidate line
    , Just rawCells <- splitPipeRow line ->
        let cells = map (renderInline Plain) rawCells
         in (TableBody alignments header (cells : revBody) (count + 1), [])
    | otherwise ->
        let (next, blocks) = stepRendered Prose line
         in (next, makeTable alignments header revBody : blocks)
  Prose
    | lengthWord8 line > maxHighlightBytes ->
        (Prose, [Wrapped {firstPrefix = [], nextPrefix = [], content = spans Plain line}])
    | Just (character, run, rest) <- fenceOf line ->
        (Fenced character run, [FenceOpen {prefix = [], label = Text.strip rest}])
    | isTableCandidate line
    , Just headerCells <- splitPipeRow line ->
        (TableCandidate line headerCells, [])
    | otherwise -> (Prose, [renderBlock Plain line])

codeBody :: Text -> Block
codeBody line =
  Wrapped
    { firstPrefix = [Span Marker "│ "]
    , nextPrefix = [Span Marker "│ "]
    , content = spans CodeBlock line
    }

makeTable :: [Alignment] -> [[Span]] -> [[[Span]]] -> Block
makeTable alignments header revBody =
  TableBlock
    Table
      { alignments
      , rows = HeaderRow header : DividerRow : map BodyRow (reverse revBody)
      }

indentOf :: Text -> Maybe (Text, Text)
indentOf line = do
  let (indent, body) = Text.span (== ' ') line
  guard (Text.length indent <= 3)
  pure (indent, body)

fenceOf :: Text -> Maybe (Char, Int, Text)
fenceOf line = do
  (_, body) <- indentOf line
  (character, _) <- Text.uncons body
  guard (character == '`' || character == '~')
  let (run, rest) = Text.span (== character) body
  guard (Text.length run >= 3)
  guard (character /= '`' || not (Text.any (== '`') rest))
  pure (character, Text.length run, rest)

headingOf :: Text -> Maybe (Int, Text)
headingOf line = do
  (_, body) <- indentOf line
  let (hashes, rest) = Text.span (== '#') body
      level = Text.length hashes
  guard (level >= 1 && level <= 6)
  guard (maybe True (isSpace . fst) (Text.uncons rest))
  pure (level, stripClosingHashes (Text.stripStart rest))

stripClosingHashes :: Text -> Text
stripClosingHashes text = case Text.unsnoc withoutHashes of
  Just (before, lastChar)
    | not (Text.null hashes) && isSpace lastChar -> Text.stripEnd before
  Nothing
    | not (Text.null hashes) -> Text.empty
  _ -> trimmed
  where
    trimmed = Text.stripEnd text
    withoutHashes = Text.dropWhileEnd (== '#') trimmed
    hashes = Text.drop (Text.length withoutHashes) trimmed

isHeading :: Text -> Bool
isHeading line = case headingOf line of
  Just _ -> True
  Nothing -> False

isRule :: Text -> Bool
isRule line = case indentOf line of
  Just (_, body) -> case Text.uncons marks of
    Just (character, _) ->
      character `elem` ['-', '*', '_']
        && Text.all (== character) marks
        && Text.length marks >= 3
        && Text.all (`elem` [' ', '\t', character]) body
    Nothing -> False
    where
      marks = Text.filter (not . isSpace) body
  Nothing -> False

quoteOf :: Text -> Maybe (Text, Text)
quoteOf line = do
  (indent, body) <- indentOf line
  ('>', rest) <- Text.uncons body
  let (space, content) = Text.splitAt 1 rest
      quoted
        | space == " " = (indent <> "> ", content)
        | otherwise = (indent <> ">", rest)
  pure quoted

bulletOf :: Text -> Maybe (Text, Text, Text)
bulletOf = bullet (\_ character -> character `elem` ['-', '*', '+'])

isTableCandidate :: Text -> Bool
isTableCandidate line =
  not (Text.all isSpace line)
    && isNothing (fenceOf line)
    && not (isHeading line)
    && not (isRule line)
    && isNothing (quoteOf line)
    && isNothing (bulletOf line)

splitPipeRow :: Text -> Maybe [Text]
splitPipeRow line = do
  let (hasPipe, parts) = splitUnescapedPipes (Text.strip line)
  guard hasPipe
  let trimmedFront = dropEmptyEdge parts
      trimmedBoth = reverse (dropEmptyEdge (reverse trimmedFront))
      cleaned = map (unescapePipe . Text.strip) trimmedBoth
  guard (not (null cleaned))
  pure cleaned
  where
    dropEmptyEdge = \case
      first : rest | Text.null (Text.strip first) -> rest
      other -> other

splitUnescapedPipes :: Text -> (Bool, [Text])
splitUnescapedPipes = go False Text.empty []
  where
    go seen current acc text = case Text.uncons text of
      Nothing -> (seen, reverse (current : acc))
      Just ('\\', rest)
        | Just ('|', after) <- Text.uncons rest ->
            go seen (current <> "\\|") acc after
      Just ('`', _) ->
        let (ticks, afterTicks) = Text.span (== '`') text
         in case findRun '`' (Text.length ticks) afterTicks of
              Just (codeBodyText, rest) ->
                go seen (current <> ticks <> codeBodyText <> ticks) acc rest
              Nothing ->
                go seen (current <> ticks) acc afterTicks
      Just ('|', rest) ->
        go True Text.empty (current : acc) rest
      Just (character, rest) ->
        go seen (Text.snoc current character) acc rest

unescapePipe :: Text -> Text
unescapePipe = Text.replace "\\|" "|"

delimiterRow :: Text -> Maybe [Alignment]
delimiterRow line = do
  cells <- splitPipeRow line
  traverse parseAlignment cells

parseAlignment :: Text -> Maybe Alignment
parseAlignment cell = do
  guard (not (Text.null cell))
  let (hasLeft, afterLeft) = case Text.stripPrefix ":" cell of
        Just rest -> (True, rest)
        Nothing -> (False, cell)
      (hasRight, middle) = case Text.stripSuffix ":" afterLeft of
        Just rest -> (True, rest)
        Nothing -> (False, afterLeft)
  guard (not (Text.null middle) && Text.all (== '-') middle)
  pure (alignmentOf hasLeft hasRight)
  where
    alignmentOf True True = AlignCenter
    alignmentOf False True = AlignRight
    alignmentOf _ False = AlignLeft

rawBlock :: Style -> Text -> [Span]
rawBlock base line
  | isHeading line = spans Heading line
  | isRule line = spans Rule line
  | Just (marker, rest) <- quoteOf line = spans Marker marker <> rawBlock Quote rest
  | Just (indent, marker, rest) <- bulletOf line =
      spans base indent <> spans Bullet marker <> rawInline base rest
  | otherwise = rawInline base line

headingStyle :: Int -> Style
headingStyle = \case
  1 -> Heading1
  2 -> Heading2
  3 -> Heading3
  _ -> Heading

checkboxOf :: Text -> Maybe (Style, Text, Text)
checkboxOf rest = case Text.splitAt 4 rest of
  (" [ ]", after) | bounded after -> Just (Bullet, "☐ ", Text.dropWhile (== ' ') after)
  (" [x]", after) | bounded after -> Just (CheckDone, "☑ ", Text.dropWhile (== ' ') after)
  (" [X]", after) | bounded after -> Just (CheckDone, "☑ ", Text.dropWhile (== ' ') after)
  _ -> Nothing
  where
    bounded after = maybe True (isSpace . fst) (Text.uncons after)

renderBlock :: Style -> Text -> Block
renderBlock base line
  | Just (level, title) <- headingOf line =
      Wrapped
        { firstPrefix = []
        , nextPrefix = []
        , content = renderInline (combine base (headingStyle level)) title
        }
  | isRule line = RuleLine {prefix = [], style = Rule}
  | Just (_, rest) <- quoteOf line =
      prefixBlock [Span Marker "│ "] (renderBlock Quote rest)
  | Just (indent, marker, rest) <- bulletOf line = renderListItem base indent marker rest
  | Just (label, target, title) <- referenceLinkOf line =
      let caption
            | Text.null title = target
            | otherwise = title
          linkStyle = combine base (LinkTo target Link)
       in Wrapped
            { firstPrefix = [Span Bullet ("[" <> label <> "] ")]
            , nextPrefix = [Span Plain (Text.replicate (Text.length label + 3) " ")]
            , content =
                merge
                  ( spans linkStyle caption
                      <> [Span (LinkTo target Marker) " ↗"]
                  )
            }
  | otherwise =
      Wrapped {firstPrefix = [], nextPrefix = [], content = renderInline base line}

referenceLinkOf :: Text -> Maybe (Text, Text, Text)
referenceLinkOf line = do
  (_, body) <- indentOf line
  afterOpen <- Text.stripPrefix "[" body
  (label, afterClose) <- parseBracketLabel afterOpen
  guard (not (Text.null (Text.strip label)))
  afterColon <- Text.stripPrefix ":" afterClose
  let rest = Text.stripStart afterColon
  guard (not (Text.null rest))
  (target, afterTarget) <- case Text.stripPrefix "<" rest of
    Just angled ->
      let (inner, closing) = Text.break (== '>') angled
       in case Text.stripPrefix ">" closing of
            Just more | not (Text.null inner) -> Just (inner, Text.stripStart more)
            _ -> Nothing
    Nothing ->
      let (url, more) = Text.break isSpace rest
       in case startsUrl url of
            True -> Just (url, Text.stripStart more)
            False -> Nothing
  guard (startsUrl target)
  let title = unquoteTitle afterTarget
  pure (Text.strip label, target, title)

unquoteTitle :: Text -> Text
unquoteTitle text = case Text.uncons trimmed of
  Just (quote, rest)
    | quote `elem` ['"', '\'']
    , Just inner <- Text.stripSuffix (Text.singleton quote) rest ->
        inner
  Just ('(', rest)
    | Just inner <- Text.stripSuffix ")" rest -> inner
  _ -> Text.empty
  where
    trimmed = Text.strip text

renderListItem :: Style -> Text -> Text -> Text -> Block
renderListItem base indent marker rest
  | isUnordered
  , Just (checkStyle, glyph, after) <- checkboxOf rest =
      Wrapped
        { firstPrefix = merge (spans base indent <> [Span checkStyle glyph])
        , nextPrefix = spans base (indent <> "  ")
        , content = renderInline base after
        }
  | isUnordered =
      let glyph = bulletGlyph (Text.length indent) <> " "
       in Wrapped
            { firstPrefix = merge (spans base indent <> [Span Bullet glyph])
            , nextPrefix = spans base (indent <> "  ")
            , content = renderInline base (Text.dropWhile (== ' ') rest)
            }
  | otherwise =
      let lead = marker <> " "
       in Wrapped
            { firstPrefix = merge (spans base indent <> [Span Bullet lead])
            , nextPrefix = spans base (indent <> Text.replicate (Text.length lead) " ")
            , content = renderInline base (Text.dropWhile (== ' ') rest)
            }
  where
    isUnordered = marker `elem` ["-", "*", "+"]

findRun :: Char -> Int -> Text -> Maybe (Text, Text)
findRun character size = search Text.empty
  where
    search seen text
      | Text.null from = Nothing
      | Text.length run == size = Just (seen <> before, after)
      | otherwise = search (seen <> before <> run) after
      where
        (before, from) = Text.break (== character) text
        (run, after) = Text.span (== character) from

findClosing :: Char -> Int -> Text -> Maybe (Text, Text)
findClosing character size = search Text.empty
  where
    search seen text
      | Text.null text = Nothing
      | Just ('\\', rest) <- Text.uncons text = case Text.uncons rest of
          Just (escaped, tailText)
            | isPunctuation escaped || isSymbol escaped ->
                search (seen <> Text.pack ['\\', escaped]) tailText
          _ -> search (seen <> "\\") rest
      | Text.null from = Nothing
      | Text.null run = search (seen <> before) from
      | Text.length run == size = Just (seen <> before, after)
      | Text.length run > size
      , let prefix = seen <> before
      , not (Text.null prefix)
      , not (isSpace (Text.last prefix)) =
          Just (prefix <> Text.take (Text.length run - size) run, after)
      | otherwise = search (seen <> before <> run) after
      where
        (before, from) = Text.break (\c -> c == character || c == '\\') text
        (run, after) = Text.span (== character) from

isSpecial :: Char -> Bool
isSpecial character = character `elem` ['\\', '`', '*', '_', '~', '[', '!', '<', 'h']

rawInline :: Style -> Text -> [Span]
rawInline base = go Nothing
  where
    go previous text = case Text.uncons text of
      Nothing -> []
      Just (character, rest) -> case character of
        '\\'
          | Just (escaped, after) <- Text.uncons rest
          , isPunctuation escaped || isSymbol escaped ->
              Span base (Text.pack [character, escaped]) : go (Just escaped) after
        '`' -> code text
        '*' -> delimited previous '*' text
        '_' -> delimited previous '_' text
        '~' -> strike previous text
        '[' -> link Text.empty text
        '!' | "[" `Text.isPrefixOf` rest -> link "!" rest
        '<' -> autolink previous text
        'h'
          | not (isWordCharacter previous)
          , startsUrl text ->
              let (url, after) = bareUrl text
               in Span Url url : go (Just (Text.last url)) after
        _ -> plain previous text

    plain previous text = Span base run : go (lastOf previous run) after
      where
        (run, after) = plainRun isSpecial text

    lastOf previous run
      | Text.null run = previous
      | otherwise = Just (Text.last run)

    literal previous text size =
      let (run, after) = Text.splitAt size text
       in Span base run : go (lastOf previous run) after

    code text = case findRun '`' size after of
      Just (content, rest) -> Span Code (ticks <> content <> ticks) : go (Just '`') rest
      Nothing -> Span base ticks : go (Just '`') after
      where
        (ticks, after) = Text.span (== '`') text
        size = Text.length ticks

    strike previous text
      | size /= 2 = literal previous text size
      | otherwise = case findRun '~' 2 after of
          Just (content, rest)
            | validDelimiter '~' content rest ->
                [Span Marker run, Span Strike content, Span Marker run]
                  <> go (Just '~') rest
          _ -> literal previous text size
      where
        (run, after) = Text.span (== '~') text
        size = Text.length run

    delimited previous delimiter text
      | size > 2 = literal previous text size
      | delimiter == '_' && isWordCharacter previous = literal previous text size
      | otherwise = case findRun delimiter size after of
          Just (content, rest)
            | validDelimiter delimiter content rest ->
                [Span Marker run, Span style content, Span Marker run]
                  <> go (Just delimiter) rest
          _ -> literal previous text size
      where
        (run, after) = Text.span (== delimiter) text
        size = Text.length run
        style
          | size == 2 = Strong
          | otherwise = Emphasis

    link bang text = case Text.break (== ']') label of
      (inner, closing)
        | "](" `Text.isPrefixOf` closing
        , (target, after) <- Text.break (== ')') (Text.drop 2 closing)
        , not (Text.null after) ->
            Span Link (bang <> "[" <> inner <> "]")
              : Span Url ("(" <> target <> ")")
              : go (Just ')') (Text.drop 1 after)
      _ -> Span base (bang <> "[") : go (Just '[') label
      where
        label = Text.drop 1 text

    autolink previous text = case angleUrl text of
      Just (url, after) -> Span Url url : go (Just '>') after
      Nothing -> literal previous text 1

validDelimiter :: Char -> Text -> Text -> Bool
validDelimiter delimiter content rest =
  not (Text.null content)
    && not (isSpace (Text.head content))
    && not (isSpace (Text.last content))
    && (delimiter /= '_' || not (isWordCharacter (fst <$> Text.uncons rest)))

trimCodeSpan :: Text -> Text
trimCodeSpan content
  | Text.length content >= 2
  , Text.head content == ' '
  , Text.last content == ' '
  , not (Text.all (== ' ') content) =
      Text.drop 1 (Text.dropEnd 1 content)
  | otherwise = content

renderInline :: Style -> Text -> [Span]
renderInline base = merge . go Nothing
  where
    go previous text = case Text.uncons text of
      Nothing -> []
      Just (character, rest) -> case character of
        '\\'
          | Just (escaped, after) <- Text.uncons rest
          , isPunctuation escaped || isSymbol escaped ->
              Span base (Text.singleton escaped) : go (Just escaped) after
        '`' -> code text
        '*' -> delimited previous '*' text
        '_' -> delimited previous '_' text
        '~' -> strike previous text
        '[' -> link False text
        '!' | "[" `Text.isPrefixOf` rest -> link True rest
        '<' -> autolink previous text
        'h'
          | not (isWordCharacter previous)
          , startsUrl text ->
              let (url, after) = bareUrl text
               in Span (combine base (LinkTo url Url)) url : go (Just (Text.last url)) after
        _ -> plain previous text

    plain previous text = Span base run : go (lastOf previous run) after
      where
        (run, after) = plainRun isSpecial text

    lastOf previous run
      | Text.null run = previous
      | otherwise = Just (Text.last run)

    literal previous text size =
      let (run, after) = Text.splitAt size text
       in Span base run : go (lastOf previous run) after

    code text = case findRun '`' size after of
      Just (content, rest) ->
        spans (combine base Code) (trimCodeSpan content) <> go (Just '`') rest
      Nothing -> Span base ticks : go (Just '`') after
      where
        (ticks, after) = Text.span (== '`') text
        size = Text.length ticks

    strike previous text
      | size /= 2 = literal previous text size
      | otherwise = case findClosing '~' 2 after of
          Just (content, rest)
            | validDelimiter '~' content rest ->
                renderInline (combine base Strike) content <> go (Just '~') rest
          _ -> literal previous text size
      where
        (run, after) = Text.span (== '~') text
        size = Text.length run

    delimited previous delimiter text
      | size > 3 = literal previous text size
      | delimiter == '_' && isWordCharacter previous = literal previous text size
      | otherwise = case findClosing delimiter size after of
          Just (content, rest)
            | validDelimiter delimiter content rest ->
                renderInline (combine base style) content <> go (Just delimiter) rest
          _ -> literal previous text size
      where
        (run, after) = Text.span (== delimiter) text
        size = Text.length run
        style = case size of
          3 -> combine Strong Emphasis
          2 -> Strong
          _ -> Emphasis

    link isImage text = case parseBracketLabel label of
      Just (inner, closing)
        | Just afterOpenParen <- Text.stripPrefix "(" closing
        , Just (target, after) <- parseLinkDestination afterOpenParen ->
            renderedLink isImage inner target <> go (Just ')') after
      _ ->
        let opener
              | isImage = "!["
              | otherwise = "["
         in Span base opener : go (Just '[') label
      where
        label = Text.drop 1 text

    renderedLink isImage inner target
      | isImage =
          let caption
                | Text.null inner = "image"
                | otherwise = inner
              style = linkTarget target (combine base Link)
           in spans style caption <> arrowSuffix target
      | Text.null inner = spans (linkTarget target (combine base Url)) target
      | inner == target =
          spans (linkTarget target (combine base Url)) target <> arrowSuffix target
      | otherwise =
          renderInline (linkTarget target (combine base Link)) inner <> arrowSuffix target

    linkTarget target style
      | Text.null target = style
      | otherwise = LinkTo target style

    arrowSuffix target
      | Text.null target = []
      | otherwise = [Span (LinkTo target Marker) " ↗"]

    autolink previous text = case angleUrl text of
      Just (url, after) ->
        let stripped = Text.drop 1 (Text.dropEnd 1 url)
         in Span (combine base (LinkTo stripped Url)) stripped : go (Just '>') after
      Nothing -> literal previous text 1

parseBracketLabel :: Text -> Maybe (Text, Text)
parseBracketLabel = go (0 :: Int) Text.empty
  where
    go depth acc text = case Text.uncons text of
      Nothing -> Nothing
      Just ('\\', rest)
        | Just (escaped, after) <- Text.uncons rest ->
            go depth (acc <> Text.pack ['\\', escaped]) after
      Just ('`', _) ->
        let (ticks, afterTicks) = Text.span (== '`') text
         in case findRun '`' (Text.length ticks) afterTicks of
              Just (content, rest) ->
                go depth (acc <> ticks <> content <> ticks) rest
              Nothing ->
                go depth (acc <> ticks) afterTicks
      Just ('[', rest) -> go (depth + 1) (Text.snoc acc '[') rest
      Just (']', rest)
        | depth == 0 -> Just (acc, rest)
        | otherwise -> go (depth - 1) (Text.snoc acc ']') rest
      Just (character, rest) -> go depth (Text.snoc acc character) rest

parseLinkDestination :: Text -> Maybe (Text, Text)
parseLinkDestination raw = case Text.stripPrefix "<" trimmed of
  Just angled ->
    let (url, rest) = Text.break (== '>') angled
     in case Text.stripPrefix ">" rest of
          Just afterAngle -> finishAfterUrl (Text.strip url) afterAngle
          Nothing -> Nothing
  Nothing -> parseBalanced (0 :: Int) Text.empty trimmed
  where
    trimmed = Text.stripStart raw

    finishAfterUrl url rest = case Text.uncons (Text.stripStart rest) of
      Just (')', after) -> Just (url, after)
      Just (quote, afterQuote)
        | quote `elem` ['"', '\''] ->
            let (_, afterTitle) = Text.break (== quote) afterQuote
             in case Text.stripPrefix (Text.singleton quote) afterTitle of
                  Just afterClose -> case Text.uncons (Text.stripStart afterClose) of
                    Just (')', after) -> Just (url, after)
                    _ -> Nothing
                  Nothing -> Nothing
      _ -> Nothing

    parseBalanced depth acc text = case Text.uncons text of
      Nothing -> Nothing
      Just ('\\', rest)
        | Just (escaped, after) <- Text.uncons rest ->
            parseBalanced depth (Text.snoc acc escaped) after
      Just ('(', rest) -> parseBalanced (depth + 1) (Text.snoc acc '(') rest
      Just (')', rest)
        | depth == 0 -> Just (Text.stripEnd acc, rest)
        | otherwise -> parseBalanced (depth - 1) (Text.snoc acc ')') rest
      Just (character, rest)
        | isSpace character && depth == 0 -> finishAfterUrl (Text.stripEnd acc) rest
        | otherwise -> parseBalanced depth (Text.snoc acc character) rest
