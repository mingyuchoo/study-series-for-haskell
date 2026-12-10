module Presentation.View
  ( render
  ) where

import Chat.Conversation qualified as Conversation
import Chat.Prompt qualified as Prompt
import Data.Maybe (fromMaybe, maybeToList)
import Data.Text (Text)
import Data.Text qualified as Text
import Graphics.Vty.Attributes (Attr)
import Graphics.Vty.Attributes qualified as Attributes
import Graphics.Vty.Image (Image)
import Graphics.Vty.Image qualified as Image
import Identity.AuthStatus qualified as AuthStatus
import Kernel.Provider qualified as Provider
import Kernel.ToolActivity qualified as ToolActivity
import Presentation.App (Model)
import Presentation.App qualified as App
import Presentation.AppInfo qualified as AppInfo
import Presentation.Editor qualified as Editor
import Presentation.Layout qualified as Layout
import Presentation.Syntax qualified as Syntax
import Presentation.Transcript qualified as Transcript

data RowHighlight
  = NoHighlight
  | RegionHighlight
  | CursorHighlight
  deriving stock (Eq, Show)

lineImage :: Int -> Attr -> Text -> Image
lineImage width attr text = Image.text' attr (Transcript.fitRight (Transcript.printable text) width)

filledLineImage :: Int -> Attr -> Text -> Image
filledLineImage width attr text =
  Image.horizCat [label, Image.charFill attr ' ' (max 0 (width - Image.imageWidth label)) 1]
  where
    label = lineImage width attr text

segmentsImage :: Int -> RowHighlight -> [Transcript.Segment] -> Image
segmentsImage width mode = \case
  [] -> case mode of
    NoHighlight -> Image.text' Attributes.defAttr Text.empty
    _ -> Image.charFill (fillAttr mode) ' ' width 1
  segments ->
    let content = Image.horizCat (go width segments)
        trail = case mode of
          NoHighlight -> Image.emptyImage
          _ ->
            Image.charFill
              (fillAttr mode)
              ' '
              (max 0 (width - Image.imageWidth content))
              1
     in Image.horizCat [content, trail]
  where
    fillAttr = \case
      CursorHighlight -> Attributes.defAttr `Attributes.withStyle` Attributes.reverseVideo
      RegionHighlight -> Attributes.defAttr `Attributes.withBackColor` Attributes.blue
      NoHighlight -> Attributes.defAttr
    applyAttr attr = case mode of
      CursorHighlight -> attr `Attributes.withStyle` Attributes.reverseVideo
      RegionHighlight -> attr `Attributes.withBackColor` Attributes.blue
      NoHighlight -> attr
    go room = \case
      [] -> []
      segment : rest ->
        let fitted = Transcript.fitRight (Transcript.printable segment.text) room
         in Image.text' (applyAttr segment.attr) fitted
              : go (room - Transcript.textWidth fitted) rest

bar :: Int -> Attr -> Text -> Image
bar width attr text =
  Image.horizCat [label, Image.charFill attr ' ' (width - Image.imageWidth label) 1]
  where
    label = lineImage width attr text

foreground :: Attributes.Color -> Attr
foreground = Attributes.withForeColor Attributes.defAttr

styled :: Attributes.Color -> Attributes.Style -> Attr
styled color = Attributes.withStyle (foreground color)

authSummary :: App.Auth -> Text
authSummary = \case
  App.Unknown -> "checking…"
  App.SignedIn status -> maybe "signed in" ("signed in as " <>) status.account
  App.SignedOut -> "signed out"
  App.Unavailable -> "unavailable"

shortSession :: Text -> Text
shortSession session
  | Text.length session > 12 = Text.take 12 session <> "…"
  | otherwise = session

header :: Model -> Int -> Image
header model width =
  bar
    width
    (Attributes.defAttr `Attributes.withStyle` Attributes.reverseVideo)
    (Text.intercalate " · " fields)
  where
    options = Conversation.options model.conversation
    session =
      maybe
        "new session"
        (\current -> "session " <> shortSession current)
        (Conversation.sessionId model.conversation)
    fields =
      [ " " <> AppInfo.name
      , Provider.displayName model.provider
      , authSummary (App.authOf model model.provider)
      , "model " <> fromMaybe "default" options.model
      , session
      ]
        <> ["raw" | Layout.mode model.transcript == Syntax.Raw]

dialogImage :: Int -> App.DialogView -> Image
dialogImage width shown =
  Image.vertCat
    (map (lineImage width attr) ((Text.replicate width "-" : shown.rows) <> [shown.footer]))
  where
    attr = foreground Attributes.brightMagenta

positionText :: Int -> Int -> Int -> Text
positionText total height offset
  | limit <= 0 = "All"
  | offset <= 0 = "Bottom"
  | offset >= limit = "Top"
  | otherwise =
      "↑ "
        <> Text.pack (show offset)
        <> " lines ("
        <> Text.pack (show percent)
        <> "%)"
  where
    limit = max 0 (total - height)
    percent = ((limit - offset) * 100) `div` limit

toolsSummary :: Model -> Text
toolsSummary model
  | App.toolsPaneVisible model = Text.empty
  | running > 0 = " · Tools: " <> Text.pack (show running) <> " running (C-x t)"
  | totalTools > 0 = " · C-x t: tools (" <> Text.pack (show totalTools) <> ")"
  | otherwise = Text.empty
  where
    running = App.runningToolCount model
    totalTools = length model.tools

transcriptContext :: Model -> Int -> Text
transcriptContext model bodyHeight = case model.transcriptMark of
  Just mark ->
    let count = abs (model.transcriptCursor - mark) + 1
     in " [TRANSCRIPT · REGION "
          <> Text.pack (show count)
          <> " lines] M-w: copy · C-g: clear mark"
  Nothing -> case App.selectedLine model of
    Just line -> case line.tag of
      Transcript.HistoryLine _ ->
        " [TRANSCRIPT] Prompt history · Enter: load into input · M-w: copy · q: input"
      Transcript.SessionLine sid ->
        " [TRANSCRIPT] Session " <> sid <> " · Enter: resume · M-w: copy · q: input"
      Transcript.CodeOpen {} -> codeHint
      Transcript.CodeBodyFirst -> codeHint
      Transcript.CodeBodyCont -> codeHint
      Transcript.CodeClose -> codeHint
      Transcript.CodeFolded {} -> codeHint
      Transcript.CollapsedBlock ->
        " [TRANSCRIPT] Folded reply · Tab: expand · c: copy full reply · q: input"
      Transcript.PlainLine -> case Transcript.lineFirstUrl line of
        Just target ->
          " [TRANSCRIPT] URL: " <> target <> " · Enter/M-w: copy · Tab: fold · q: input"
        Nothing -> defaultHint
    Nothing -> defaultHint
  where
    codeHint =
      " [TRANSCRIPT] Code block · Tab: fold/expand · c: copy code · C-SPC/M-w: copy"
    defaultHint =
      " [TRANSCRIPT] "
        <> positionText (Layout.total model.transcript) bodyHeight model.scroll
        <> " · C-p/n: move · Tab: fold · C-SPC/M-w: copy · C-x o: next"

statusLine :: Model -> Int -> Int -> Image
statusLine model width bodyHeight = bar width attr text
  where
    activeAttr = foreground Attributes.brightCyan `Attributes.withStyle` Attributes.reverseVideo
    normalAttr = foreground Attributes.brightBlack `Attributes.withStyle` Attributes.reverseVideo
    toolsRows = max 1 (bodyHeight - 1)
    toolsContentW = max 1 (App.toolsPaneWidth model - 2)
    toolsTotalCount = length (App.toolsLines toolsContentW model.expandedTools model.tools)
    (attr, text)
      | model.prefix == App.CtrlX =
          ( activeAttr
          , " C-x-  (o: switch pane · t: toggle tools · 1: close tools · C-c: quit · C-g: cancel)"
          )
      | Just flash <- model.clipboardStatus = (activeAttr, " " <> flash)
      | Just current <- model.search =
          let matchStatus = case App.searchMatch model of
                Just _ -> "Enter: accept · C-r/C-s: prev/next · C-g: cancel"
                Nothing -> "no match · C-g: cancel"
           in (activeAttr, " (reverse-i-search)`" <> current.query <> "`: " <> matchStatus)
      | Just _ <- App.dialog model = (normalAttr, " Waiting for your answer")
      | model.focus == App.Tools =
          ( activeAttr
          , " [TOOLS] "
              <> positionText toolsTotalCount toolsRows model.toolsScroll
              <> " · C-p/n: move · Tab/Enter: details · M-w: copy · C-x o: next"
          )
      | model.focus == App.Transcript = (activeAttr, transcriptContext model bodyHeight)
      | Just activity <- App.activity model =
          (normalAttr, " " <> activity <> "… (C-c to cancel)" <> toolsSummary model)
      | model.scroll > 0 =
          ( normalAttr
          , " Scrolled up "
              <> Text.pack (show model.scroll)
              <> " lines (C-v/M-> to return · C-x o: transcript)"
              <> toolsSummary model
          )
      | otherwise =
          ( normalAttr
          , " Enter: send · C-r: history · C-x o: panes · C-x t: tools · /help: commands"
              <> toolsSummary model
          )

prompt :: Text
prompt = "› "

inputLine :: Model -> Int -> (Image, Int)
inputLine model width =
  ( Image.horizCat
      [ Image.text' promptAttr prompt
      , Image.text' Attributes.defAttr visibleBefore
      , Image.text' Attributes.defAttr visibleAfter
      ]
  , cursor
  )
  where
    promptAttr = case model.focus of
      App.Input -> foreground Attributes.brightCyan `Attributes.withStyle` Attributes.bold
      _ -> foreground Attributes.brightBlack
    before = Editor.beforeCursor model.editor
    after = Text.drop (Text.length before) (Editor.contents model.editor)
    room = max 1 (width - Transcript.textWidth prompt - 1)
    visibleBefore = Transcript.fitLeft before room
    cursor = Transcript.textWidth prompt + Transcript.textWidth visibleBefore
    visibleAfter = Transcript.fitRight after (width - cursor)

scrollbar :: Bool -> Int -> Int -> Int -> Image
scrollbar focused total height offset
  | total <= height = Image.charFill Attributes.defAttr ' ' 1 height
  | otherwise = Image.vertCat [cell row | row <- [0 .. height - 1]]
  where
    limit = max 1 (total - height)
    thumbSize = max 1 (min height ((height * height) `div` total))
    maxTop = height - thumbSize
    thumbTop = maxTop - ((offset * maxTop) `div` limit)
    thumbAttr
      | focused = foreground Attributes.brightCyan
      | otherwise = foreground Attributes.white
    trackAttr = foreground Attributes.brightBlack
    cell row
      | row >= thumbTop && row < thumbTop + thumbSize = Image.char thumbAttr '┃'
      | otherwise = Image.char trackAttr '│'

rowHighlight :: Model -> Int -> RowHighlight
rowHighlight model offset
  | model.focus /= App.Transcript = NoHighlight
  | offset == model.transcriptCursor = CursorHighlight
  | Just mark <- model.transcriptMark
  , offset >= min mark model.transcriptCursor
  , offset <= max mark model.transcriptCursor =
      RegionHighlight
  | otherwise = NoHighlight

transcript :: Model -> Int -> Int -> Image
transcript model width height = Image.horizCat [body, barCol]
  where
    contentWidth = max 1 (width - 1)
    visible = Layout.window model.transcript height model.scroll
    visibleCount = length visible
    offsetOf index = model.scroll + (visibleCount - 1 - index)
    image =
      Image.vertCat
        [ segmentsImage contentWidth (rowHighlight model (offsetOf index)) line.segments
        | (index, line) <- zip [0 ..] visible
        ]
    body =
      Image.resize
        contentWidth
        height
        (Image.pad 0 (max 0 (height - Image.imageHeight image)) 0 0 image)
    barCol =
      scrollbar
        (model.focus == App.Transcript)
        (Layout.total model.transcript)
        height
        model.scroll

toolLineAttr :: App.ToolLine -> Attr
toolLineAttr item = case item.status of
  Nothing
    | "Turn " `Text.isPrefixOf` item.text -> styled Attributes.cyan Attributes.bold
    | otherwise -> foreground Attributes.brightBlack
  Just ToolActivity.Pending -> foreground Attributes.brightBlack
  Just ToolActivity.Running -> styled Attributes.brightYellow Attributes.bold
  Just ToolActivity.Completed -> foreground Attributes.green
  Just ToolActivity.Failed -> styled Attributes.brightRed Attributes.bold

toolsHeader :: Model -> Int -> Image
toolsHeader model width =
  Image.resizeWidth width $
    Image.horizCat
      [ Image.text' ruleAttr "── "
      , Image.text' labelAttr shown
      , Image.text' ruleAttr (" " <> Text.replicate trail "─")
      ]
  where
    running = App.runningToolCount model
    label
      | running > 0 = "Tools (" <> Text.pack (show running) <> " running)"
      | null model.tools = "Tools"
      | otherwise = "Tools (" <> Text.pack (show (length model.tools)) <> ")"
    shown = Transcript.fitRight label (max 1 (width - 4))
    trail = max 0 (width - 4 - Transcript.textWidth shown)
    (labelAttr, ruleAttr)
      | model.focus == App.Tools =
          (styled Attributes.brightCyan Attributes.bold, foreground Attributes.brightCyan)
      | otherwise =
          (styled Attributes.yellow Attributes.bold, foreground Attributes.brightBlack)

toolsPane :: Model -> Int -> Int -> Image
toolsPane model paneWidth height =
  Image.resize paneWidth height $
    Image.horizCat [divider, rightBody]
  where
    dividerAttr
      | model.focus == App.Tools = foreground Attributes.brightCyan
      | otherwise = foreground Attributes.brightBlack
    divider = Image.charFill dividerAttr '│' 1 height
    innerWidth = max 1 (paneWidth - 1)
    contentWidth = max 1 (innerWidth - 1)
    bodyRows = max 1 (height - 1)
    allRows = App.toolsLines contentWidth model.expandedTools model.tools
    total = length allRows
    wanted = bodyRows + model.toolsScroll
    visible = take bodyRows (drop (max 0 (total - wanted)) allRows)
    visibleCount = length visible
    renderToolRow index item =
      let selected =
            model.focus == App.Tools
              && model.toolsScroll + (visibleCount - 1 - index) == model.toolsCursor
          baseAttr = toolLineAttr item
       in case selected of
            True ->
              filledLineImage
                contentWidth
                (baseAttr `Attributes.withStyle` Attributes.reverseVideo)
                item.text
            False -> lineImage contentWidth baseAttr item.text
    rowsImage = Image.vertCat (zipWith renderToolRow [0 ..] visible)
    paddedRows = Image.resize contentWidth bodyRows rowsImage
    barCol = scrollbar (model.focus == App.Tools) total bodyRows model.toolsScroll
    rightBody
      | height <= 1 = toolsHeader model innerWidth
      | otherwise =
          Image.vertCat
            [ toolsHeader model innerWidth
            , Image.horizCat [paddedRows, barCol]
            ]

bodyArea :: Model -> Int -> Int -> Image
bodyArea model width height
  | App.toolsPaneVisible model =
      Image.horizCat
        [ transcript model (App.transcriptPaneWidth model) height
        , toolsPane model (App.toolsPaneWidth model) height
        ]
  | otherwise = transcript model width height

cursorVisible :: Model -> Bool
cursorVisible model = case App.dialog model of
  Just (App.Permission _) -> False
  Just App.Questions {} -> True
  Nothing -> model.focus == App.Input

render :: Model -> (Image, Maybe (Int, Int))
render model = (Image.resizeHeight height image, cursorPosition)
  where
    width = max 10 (fst model.size)
    height = max 4 (snd model.size)
    dialog = dialogImage width <$> App.dialogView model
    dialogHeight = maybe 0 Image.imageHeight dialog
    (input, cursor) = inputLine model width
    bodyHeight = max 1 (height - 3 - dialogHeight)
    cursorPosition
      | cursorVisible model = Just (cursor, height - 1)
      | otherwise = Nothing
    image =
      Image.vertCat $
        [header model width, bodyArea model width bodyHeight]
          <> maybeToList dialog
          <> [statusLine model width bodyHeight, input]
