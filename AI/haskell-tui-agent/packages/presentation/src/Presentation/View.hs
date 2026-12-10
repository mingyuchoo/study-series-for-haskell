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
import Presentation.App (Model)
import Presentation.App qualified as App
import Presentation.AppInfo qualified as AppInfo
import Presentation.Editor qualified as Editor
import Presentation.Layout qualified as Layout
import Presentation.Syntax qualified as Syntax
import Presentation.Transcript qualified as Transcript

lineImage :: Int -> Attr -> Text -> Image
lineImage width attr text = Image.text' attr (Transcript.fitRight (Transcript.printable text) width)

segmentsImage :: Int -> [Transcript.Segment] -> Image
segmentsImage width = \case
  [] -> Image.text' Attributes.defAttr Text.empty
  segments -> Image.horizCat (go width segments)
  where
    go room = \case
      [] -> []
      segment : rest ->
        let fitted = Transcript.fitRight (Transcript.printable segment.text) room
         in Image.text' segment.attr fitted : go (room - Transcript.textWidth fitted) rest

bar :: Int -> Attr -> Text -> Image
bar width attr text =
  Image.horizCat [label, Image.charFill attr ' ' (width - Image.imageWidth label) 1]
  where
    label = lineImage width attr text

foreground :: Attributes.Color -> Attr
foreground = Attributes.withForeColor Attributes.defAttr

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

positionLabel :: Model -> Int -> Text
positionLabel model bodyHeight
  | limit <= 0 = "All"
  | model.scroll <= 0 = "Bottom"
  | model.scroll >= limit = "Top"
  | otherwise =
      "↑ "
        <> Text.pack (show model.scroll)
        <> " lines ("
        <> Text.pack (show percent)
        <> "%)"
  where
    limit = max 0 (Layout.total model.transcript - bodyHeight)
    percent = ((limit - model.scroll) * 100) `div` limit

statusLine :: Model -> Int -> Int -> Image
statusLine model width bodyHeight = bar width attr text
  where
    activeAttr = foreground Attributes.brightCyan `Attributes.withStyle` Attributes.reverseVideo
    normalAttr = foreground Attributes.brightBlack `Attributes.withStyle` Attributes.reverseVideo
    (attr, text)
      | model.prefix == App.CtrlX =
          (activeAttr, " C-x-  (o: switch pane · C-c: quit · C-g: cancel)")
      | Just _ <- App.dialog model = (normalAttr, " Waiting for your answer")
      | model.focus == App.Transcript =
          ( activeAttr
          , " [TRANSCRIPT] "
              <> positionLabel model bodyHeight
              <> " · C-p/n ↑/↓: line · M-v/C-v: page · M-</>: top/end · C-x o/Tab/q: input"
          )
      | Just activity <- App.activity model =
          (normalAttr, " " <> activity <> "… (C-c to cancel)")
      | model.scroll > 0 =
          ( normalAttr
          , " Scrolled up "
              <> Text.pack (show model.scroll)
              <> " lines (C-v/M-> to return · C-x o: transcript)"
          )
      | otherwise =
          ( normalAttr
          , " Enter: send · C-x o/Tab: transcript · M-v/C-v: scroll · /help: commands"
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
      App.Transcript -> foreground Attributes.brightBlack
    before = Editor.beforeCursor model.editor
    after = Text.drop (Text.length before) (Editor.contents model.editor)
    room = max 1 (width - Transcript.textWidth prompt - 1)
    visibleBefore = Transcript.fitLeft before room
    cursor = Transcript.textWidth prompt + Transcript.textWidth visibleBefore
    visibleAfter = Transcript.fitRight after (width - cursor)

scrollbar :: App.Focus -> Int -> Int -> Int -> Image
scrollbar focus total height offset
  | total <= height = Image.charFill Attributes.defAttr ' ' 1 height
  | otherwise = Image.vertCat [cell row | row <- [0 .. height - 1]]
  where
    limit = max 1 (total - height)
    thumbSize = max 1 (min height ((height * height) `div` total))
    maxTop = height - thumbSize
    thumbTop = maxTop - ((offset * maxTop) `div` limit)
    thumbAttr = case focus of
      App.Transcript -> foreground Attributes.brightCyan
      App.Input -> foreground Attributes.white
    trackAttr = foreground Attributes.brightBlack
    cell row
      | row >= thumbTop && row < thumbTop + thumbSize = Image.char thumbAttr '┃'
      | otherwise = Image.char trackAttr '│'

transcript :: Model -> Int -> Int -> Image
transcript model width height = Image.horizCat [body, barCol]
  where
    contentWidth = width - 1
    visible = Layout.window model.transcript height model.scroll
    image = Image.vertCat [segmentsImage contentWidth line.segments | line <- visible]
    body =
      Image.resize
        contentWidth
        height
        (Image.pad 0 (max 0 (height - Image.imageHeight image)) 0 0 image)
    barCol = scrollbar model.focus (Layout.total model.transcript) height model.scroll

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
        [header model width, transcript model width bodyHeight]
          <> maybeToList dialog
          <> [statusLine model width bodyHeight, input]
