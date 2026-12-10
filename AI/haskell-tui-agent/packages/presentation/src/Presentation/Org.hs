module Presentation.Org
  ( State
  , start
  , baseStyle
  , isPending
  , highlight
  , step
  , flush
  ) where

import Control.Monad (guard)
import Data.Char (isAlphaNum, isSpace)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Unsafe (lengthWord8)
import Presentation.Highlight
  ( Block (..)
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

data OrgRow
  = OrgCells [[Span]]
  | OrgRule
  deriving stock (Eq, Show)

data State
  = Prose
  | Verbatim Text
  | Quoted Text
  | OrgTable [OrgRow] Int
  deriving stock (Eq, Show)

start :: State
start = Prose

baseStyle :: State -> Style
baseStyle = \case
  Verbatim _ -> CodeBlock
  Quoted _ -> Quote
  _ -> Plain

isPending :: State -> Bool
isPending = \case
  OrgTable {} -> True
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
    OrgTable revRows _ -> [makeOrgTable (reverse revRows)]
    _ -> []

rawState :: State -> State
rawState = \case
  verbatim@(Verbatim _) -> verbatim
  quoted@(Quoted _) -> quoted
  _ -> Prose

structured :: State -> Text -> (State, [Span])
structured state line = case state of
  Verbatim name
    | ends name line -> (Prose, spans Marker line)
    | otherwise -> (state, spans CodeBlock line)
  Quoted name
    | ends name line -> (Prose, spans Marker line)
    | otherwise -> (state, merge (rawListed Quote line))
  _ -> case directiveOf line of
    Just directive
      | Just name <- blockName "begin_" directive -> (opened name, spans Marker line)
      | "end_" `Text.isPrefixOf` directive -> (Prose, spans Marker line)
      | otherwise -> (Prose, spans Meta line)
    Nothing -> (Prose, merge (rawBlock line))

stepRendered :: State -> Text -> (State, [Block])
stepRendered state line = case state of
  Verbatim name
    | lengthWord8 line > maxHighlightBytes -> (state, [codeBody line])
    | ends name line -> (Prose, [FenceClose {prefix = []}])
    | otherwise -> (state, [codeBody line])
  Quoted name
    | lengthWord8 line > maxHighlightBytes -> (state, [quoteBody line])
    | ends name line -> (Prose, [Omit])
    | otherwise -> (state, [prefixBlock [Span Marker "│ "] (renderListed Quote line)])
  OrgTable revRows count
    | count < maxTableRows
    , lengthWord8 line <= maxHighlightBytes
    , Just row <- orgTableRow line ->
        (OrgTable (row : revRows) (count + 1), [])
    | otherwise ->
        let (next, blocks) = stepRendered Prose line
         in (next, makeOrgTable (reverse revRows) : blocks)
  Prose
    | lengthWord8 line > maxHighlightBytes ->
        (Prose, [Wrapped {firstPrefix = [], nextPrefix = [], content = spans Plain line}])
    | Just directive <- directiveOf line -> renderDirective line directive
    | Just row <- orgTableRow line -> (OrgTable [row] 1, [])
    | otherwise -> (Prose, [renderProseBlock line])

codeBody :: Text -> Block
codeBody line =
  Wrapped
    { firstPrefix = [Span Marker "│ "]
    , nextPrefix = [Span Marker "│ "]
    , content = spans CodeBlock line
    }

quoteBody :: Text -> Block
quoteBody line =
  Wrapped
    { firstPrefix = [Span Marker "│ "]
    , nextPrefix = [Span Marker "│ "]
    , content = spans Quote line
    }

renderDirective :: Text -> Text -> (State, [Block])
renderDirective line directive
  | Just name <- blockName "begin_" directive = case opened name of
      next@(Verbatim _) -> (next, [FenceOpen {prefix = [], label = blockLabel line name}])
      next -> (next, [Omit])
  | "end_" `Text.isPrefixOf` directive = (Prose, [Omit])
  | "title:" `Text.isPrefixOf` directive =
      let body = Text.strip (Text.drop 6 (stripDirectivePrefix line))
       in ( Prose
          , [Wrapped {firstPrefix = [], nextPrefix = [], content = renderInline Heading1 body}]
          )
  | otherwise =
      ( Prose
      ,
        [ Wrapped
            { firstPrefix = []
            , nextPrefix = []
            , content = spans Meta (stripDirectivePrefix line)
            }
        ]
      )

stripDirectivePrefix :: Text -> Text
stripDirectivePrefix line = fromMaybe line (Text.stripPrefix "#+" (Text.stripStart line))

blockLabel :: Text -> Text -> Text
blockLabel line name
  | name == "src" = case Text.words (Text.drop (Text.length "begin_src") (stripDirectivePrefix line)) of
      lang : _ -> lang
      [] -> "src"
  | otherwise = name

directiveOf :: Text -> Maybe Text
directiveOf line = Text.toLower <$> Text.stripPrefix "#+" (Text.stripStart line)

blockName :: Text -> Text -> Maybe Text
blockName prefix directive = do
  rest <- Text.stripPrefix prefix directive
  let name = Text.takeWhile (not . isSpace) rest
  guard (not (Text.null name))
  pure name

ends :: Text -> Text -> Bool
ends name line = (directiveOf line >>= blockName "end_") == Just name

opened :: Text -> State
opened name
  | name `elem` ["src", "example", "export", "comment"] = Verbatim name
  | name `elem` ["quote", "verse"] = Quoted name
  | otherwise = Prose

orgTableRow :: Text -> Maybe OrgRow
orgTableRow line = do
  let trimmed = Text.stripStart line
  afterPipe <- Text.stripPrefix "|" trimmed
  pure (parseRow afterPipe)
  where
    parseRow afterPipe
      | "-" `Text.isPrefixOf` afterPipe = OrgRule
      | otherwise =
          let body = fromMaybe afterPipe (Text.stripSuffix "|" (Text.stripEnd afterPipe))
              cells = map (renderInline Plain . Text.strip) (Text.splitOn "|" body)
           in OrgCells cells

makeOrgTable :: [OrgRow] -> Block
makeOrgTable rows = TableBlock Table {alignments = [], rows = converted}
  where
    converted = case rows of
      OrgCells header : OrgRule : rest ->
        HeaderRow header : DividerRow : map toRow rest
      _ -> map toRow rows
    toRow = \case
      OrgCells cells -> BodyRow cells
      OrgRule -> DividerRow

headingOf :: Text -> Maybe (Text, Text)
headingOf line = do
  let (stars, rest) = Text.span (== '*') line
  guard (not (Text.null stars))
  (' ', text) <- Text.uncons rest
  pure (stars <> " ", text)

headingStyle :: Int -> Style
headingStyle = \case
  1 -> Heading1
  2 -> Heading2
  3 -> Heading3
  _ -> Heading

rawTitle :: Text -> [Span]
rawTitle text = case keyword of
  "TODO" | bounded -> Span Todo keyword : spans Heading rest
  "DONE" | bounded -> Span Done keyword : spans Heading rest
  _ -> spans Heading text
  where
    (keyword, rest) = Text.splitAt 4 text
    bounded = maybe True (isSpace . fst) (Text.uncons rest)

renderTitle :: Style -> Text -> [Span]
renderTitle style text = case keyword of
  "TODO" | bounded -> Span Todo keyword : renderInline style rest
  "DONE" | bounded -> Span Done keyword : renderInline style rest
  _ -> renderInline style text
  where
    (keyword, rest) = Text.splitAt 4 text
    bounded = maybe True (isSpace . fst) (Text.uncons rest)

isComment :: Text -> Bool
isComment line = body == "#" || "# " `Text.isPrefixOf` body
  where
    body = Text.stripStart line

isRule :: Text -> Bool
isRule line = Text.length body >= 5 && Text.all (== '-') body
  where
    body = Text.strip line

fixedWidthOf :: Text -> Maybe Text
fixedWidthOf line
  | body == ":" = Just Text.empty
  | Just rest <- Text.stripPrefix ": " body = Just rest
  | otherwise = Nothing
  where
    body = Text.stripStart line

isFixedWidth :: Text -> Bool
isFixedWidth line = case fixedWidthOf line of
  Just _ -> True
  Nothing -> False

isDrawer :: Text -> Bool
isDrawer line = case Text.stripPrefix ":" (Text.strip line) >>= Text.stripSuffix ":" of
  Just name -> not (Text.null name) && Text.all isNameCharacter name
  Nothing -> False
  where
    isNameCharacter character = isAlphaNum character || character == '_' || character == '-'

checkboxes :: [Text]
checkboxes = [" [ ]", " [X]", " [x]", " [-]"]

bulletOf :: Text -> Maybe (Text, Text, Text)
bulletOf line = do
  (indent, marker, rest) <- bullet marks line
  let (box, afterBox) = Text.splitAt 4 rest
      boxed
        | box `elem` checkboxes && maybe True (isSpace . fst) (Text.uncons afterBox) =
            (indent, marker <> box, afterBox)
        | otherwise = (indent, marker, rest)
  pure boxed
  where
    marks indent character =
      character `elem` ['-', '+'] || (character == '*' && not (Text.null indent))

rawBlock :: Text -> [Span]
rawBlock line
  | Just (stars, rest) <- headingOf line = spans Heading stars <> rawTitle rest
  | isComment line = spans Comment line
  | isRule line = spans Rule line
  | isFixedWidth line = spans Code line
  | isDrawer line = spans Meta line
  | otherwise = rawListed Plain line

rawListed :: Style -> Text -> [Span]
rawListed base line = case bulletOf line of
  Just (indent, marker, rest) -> spans base indent <> spans Bullet marker <> rawInline base rest
  Nothing -> rawInline base line

renderProseBlock :: Text -> Block
renderProseBlock line
  | Just (stars, rest) <- headingOf line =
      let level = Text.length (Text.takeWhile (== '*') stars)
       in Wrapped
            { firstPrefix = []
            , nextPrefix = []
            , content = renderTitle (headingStyle level) (Text.stripStart rest)
            }
  | isComment line =
      Wrapped {firstPrefix = [], nextPrefix = [], content = spans Comment line}
  | isRule line = RuleLine {prefix = [], style = Rule}
  | Just codeText <- fixedWidthOf line =
      Wrapped
        { firstPrefix = [Span Marker "│ "]
        , nextPrefix = [Span Marker "│ "]
        , content = spans Code codeText
        }
  | isDrawer line =
      Wrapped {firstPrefix = [], nextPrefix = [], content = spans Meta line}
  | otherwise = renderListed Plain line

renderListed :: Style -> Text -> Block
renderListed base line = case bullet marks line of
  Just (indent, marker, rest) -> renderListItem base indent marker rest
  Nothing -> Wrapped {firstPrefix = [], nextPrefix = [], content = renderInline base line}
  where
    marks indent character =
      character `elem` ['-', '+'] || (character == '*' && not (Text.null indent))

orgCheckboxOf :: Text -> Maybe (Style, Text, Text)
orgCheckboxOf rest = case Text.splitAt 4 rest of
  (" [ ]", after) | bounded after -> Just (Bullet, "☐ ", Text.dropWhile (== ' ') after)
  (" [X]", after) | bounded after -> Just (CheckDone, "☑ ", Text.dropWhile (== ' ') after)
  (" [x]", after) | bounded after -> Just (CheckDone, "☑ ", Text.dropWhile (== ' ') after)
  (" [-]", after) | bounded after -> Just (CheckPartial, "⊟ ", Text.dropWhile (== ' ') after)
  _ -> Nothing
  where
    bounded after = maybe True (isSpace . fst) (Text.uncons after)

renderListItem :: Style -> Text -> Text -> Text -> Block
renderListItem base indent marker rest
  | isUnordered
  , Just (checkStyle, glyph, after) <- orgCheckboxOf rest =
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
    isUnordered = marker `elem` ["-", "+", "*"]

emphasisOf :: Char -> Maybe Style
emphasisOf = \case
  '*' -> Just Strong
  '/' -> Just Emphasis
  '_' -> Just Underline
  '+' -> Just Strike
  '=' -> Just Code
  '~' -> Just Code
  _ -> Nothing

opens :: Maybe Char -> Bool
opens =
  maybe
    True
    (\character -> isSpace character || character `elem` ['-', '(', '\'', '"', '{'])

closes :: Text -> Bool
closes after = case Text.uncons after of
  Nothing -> True
  Just (character, _) ->
    isSpace character
      || character `elem` ['-', '.', ',', ';', ':', '!', '?', '\'', ')', '}', '[', '"', '\\']

closing :: Char -> Text -> Maybe (Text, Text)
closing marker rest = do
  (first, _) <- Text.uncons rest
  guard (not (isSpace first))
  search 0 rest
  where
    search seen text = do
      let (before, from) = Text.break (== marker) text
          size = seen + Text.length before
          after = Text.drop 1 from
          endsWell
            | Text.null before = seen > 0
            | otherwise = not (isSpace (Text.last before))
          found
            | endsWell && closes after = pure (Text.take size rest, after)
            | otherwise = search (size + 1) after
      guard (not (Text.null from))
      found

rawLinkOf :: Text -> Maybe ([Span], Text)
rawLinkOf text = do
  body <- Text.stripPrefix "[[" text
  let (target, closingPart) = Text.break (== ']') body
  guard (not (Text.null target))
  case Text.stripPrefix "]]" closingPart of
    Just after -> pure ([Span Marker "[[", Span Url target, Span Marker "]]"], after)
    Nothing -> do
      described <- Text.stripPrefix "][" closingPart
      let (label, end) = Text.breakOn "]]" described
      guard (not (Text.null label) && not (Text.null end))
      pure
        ( [Span Marker "[[", Span Url target, Span Marker "][", Span Link label, Span Marker "]]"]
        , Text.drop 2 end
        )

renderLinkOf :: Style -> Text -> Maybe ([Span], Text)
renderLinkOf base text = do
  body <- Text.stripPrefix "[[" text
  let (target, closingPart) = Text.break (== ']') body
  guard (not (Text.null target))
  case Text.stripPrefix "]]" closingPart of
    Just after ->
      pure
        ( spans (combine base (LinkTo target Link)) target <> [Span (LinkTo target Marker) " ↗"]
        , after
        )
    Nothing -> do
      described <- Text.stripPrefix "][" closingPart
      let (label, end) = Text.breakOn "]]" described
      guard (not (Text.null label) && not (Text.null end))
      let rendered =
            renderInline (combine base (LinkTo target Link)) label
              <> [Span (LinkTo target Marker) " ↗"]
      pure (rendered, Text.drop 2 end)

isSpecial :: Char -> Bool
isSpecial character = character `elem` ['*', '/', '_', '+', '=', '~', '[', '<', 'h']

rawInline :: Style -> Text -> [Span]
rawInline base = go Nothing
  where
    go previous text = case Text.uncons text of
      Nothing -> []
      Just (character, rest)
        | Just style <- emphasisOf character
        , opens previous
        , Just (content, after) <- closing character rest ->
            emphasized style (Text.singleton character) content <> go (Just character) after
        | character == '['
        , Just (found, after) <- rawLinkOf text ->
            found <> go (Just ']') after
        | character == '<'
        , Just (url, after) <- angleUrl text ->
            Span Url url : go (Just '>') after
        | character == 'h'
        , not (isWordCharacter previous)
        , startsUrl text ->
            let (url, after) = bareUrl text
             in Span Url url : go (Just (Text.last url)) after
        | otherwise -> plain text

    emphasized style marker content = case style of
      Code -> [Span Code (marker <> content <> marker)]
      _ -> [Span Marker marker, Span style content, Span Marker marker]

    plain text = Span base run : go (Just (Text.last run)) after
      where
        (run, after) = plainRun isSpecial text

renderInline :: Style -> Text -> [Span]
renderInline base = merge . go Nothing
  where
    go previous text = case Text.uncons text of
      Nothing -> []
      Just (character, rest)
        | Just style <- emphasisOf character
        , opens previous
        , Just (content, after) <- closing character rest ->
            renderedEmphasis style content <> go (Just character) after
        | character == '['
        , Just (found, after) <- renderLinkOf base text ->
            found <> go (Just ']') after
        | character == '<'
        , Just (url, after) <- angleUrl text ->
            let stripped = Text.drop 1 (Text.dropEnd 1 url)
             in Span (combine base (LinkTo stripped Url)) stripped : go (Just '>') after
        | character == 'h'
        , not (isWordCharacter previous)
        , startsUrl text ->
            let (url, after) = bareUrl text
             in Span (combine base (LinkTo url Url)) url : go (Just (Text.last url)) after
        | otherwise -> plain text

    renderedEmphasis style content = case style of
      Code -> spans (combine base Code) content
      _ -> renderInline (combine base style) content

    plain text = Span base run : go (Just (Text.last run)) after
      where
        (run, after) = plainRun isSpecial text
