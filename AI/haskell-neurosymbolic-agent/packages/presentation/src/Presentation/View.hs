module Presentation.View
  ( render
  , statusText
  , paneTitle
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
import Presentation.Pane (Pane)
import Presentation.Pane qualified as Pane
import Presentation.Render qualified as Render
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
      , Render.directory (max 12 (width `div` 3)) model.directory
      ]

dialogImage :: Int -> App.DialogView -> Image
dialogImage width shown =
  Image.vertCat
    (map (lineImage width attr) ((Text.replicate width "-" : shown.rows) <> [shown.footer]))
  where
    attr = foreground Attributes.brightMagenta

statusLine :: Model -> Int -> Image
statusLine model width =
  bar
    width
    (foreground tone `Attributes.withStyle` Attributes.reverseVideo)
    text
  where
    text = statusText model
    tone
      | App.area model == App.OnInput && model.chord == App.NoChord = Attributes.brightBlack
      | otherwise = Attributes.cyan

scrolledUp :: Model -> Text
scrolledUp model = "↑ " <> Text.pack (show model.scroll) <> " lines up (PgDn: down · End: newest)"

reading :: Text
reading = "C-v/M-v: page · C-n/C-p: line · M-</M->: ends · C-x o: next · type to write"

statusText :: Model -> Text
statusText model = case (model.chord, App.dialog model, App.activity model, App.area model) of
  (App.ControlX, _, _, _) -> " C-x-  (o: other window · 1: close pane · C-c: quit · C-g: cancel)"
  (App.MetaNext, _, _, _) -> " ESC-  (v: page up · <: oldest · >: newest · C-g: cancel)"
  (_, Just _, _, _) -> " Waiting for your answer"
  (_, Nothing, Just activity, _)
    | model.scroll > 0 -> " " <> activity <> "… · " <> scrolledUp model
    | otherwise -> " " <> activity <> "… (C-g to cancel)"
  (_, Nothing, Nothing, App.OnConversation) -> " [Conversation] " <> place <> reading
  (_, Nothing, Nothing, App.OnPane) -> " [Pane] " <> reading
  (_, Nothing, Nothing, App.OnInput)
    | model.scroll > 0 -> " " <> scrolledUp model
    | otherwise ->
        " Enter: send · C-x o: other window · C-v/M-v: scroll · /help · C-x C-c: quit"
  where
    place
      | model.scroll > 0 = "↑ " <> Text.pack (show model.scroll) <> " · "
      | otherwise = ""

paneTitle :: Pane -> Text
paneTitle shown
  | shown.offset > 0 = Pane.title shown
  | otherwise = Pane.title shown <> " · C-x o: focus"

prompt :: Text
prompt = "› "

inputLine :: Model -> Int -> (Image, Int)
inputLine model width =
  ( Image.horizCat
      [ Image.text'
          (foreground Attributes.brightCyan `Attributes.withStyle` Attributes.bold)
          prompt
      , Image.text' Attributes.defAttr visibleBefore
      , Image.text' Attributes.defAttr visibleAfter
      ]
  , cursor
  )
  where
    before = Editor.beforeCursor model.composer.editor
    after = Text.drop (Text.length before) (Editor.contents model.composer.editor)
    room = max 1 (width - Transcript.textWidth prompt - 1)
    visibleBefore = Transcript.fitLeft before room
    cursor = Transcript.textWidth prompt + Transcript.textWidth visibleBefore
    visibleAfter = Transcript.fitRight after (width - cursor)

transcript :: Model -> Int -> Int -> Image
transcript model width height =
  Image.resizeHeight
    height
    (Image.pad 0 (max 0 (height - Image.imageHeight image)) 0 0 image)
  where
    visible = Layout.window model.transcript height model.scroll
    image = Image.vertCat [segmentsImage width line.segments | line <- visible]

paneImage :: Bool -> Pane -> Int -> Int -> Image
paneImage focused shown width height =
  Image.resizeHeight height (Image.vertCat (top : map row visible))
  where
    top =
      bar
        width
        (tone `Attributes.withStyle` Attributes.reverseVideo)
        (paneTitle shown)
    tone
      | focused = foreground Attributes.cyan `Attributes.withStyle` Attributes.bold
      | otherwise = Attributes.defAttr
    visible = Pane.window width (height - 1) shown
    row = Image.resizeWidth width . segmentsImage width

body :: Model -> Int -> Int -> Image
body model width height = case (Pane.split model.size model.pane, model.pane) of
  (Pane.Side columns, Just shown) ->
    Image.horizCat
      [ Image.resizeWidth left (transcript model left height)
      , Image.charFill (foreground Attributes.brightBlack) '│' 1 height
      , paneImage focused shown (width - left - 1) height
      ]
    where
      left = Pane.beside width columns
  (Pane.Below rows, Just shown) ->
    Image.vertCat
      [transcript model width (height - lower), paneImage focused shown width lower]
    where
      lower = Pane.beneath height rows
  _ -> transcript model width height
  where
    focused = App.area model == App.OnPane

render :: Model -> (Image, (Int, Int))
render model = (Image.resizeHeight height image, (cursor, height - 1))
  where
    width = max 10 (fst model.size)
    height = max 4 (snd model.size)
    dialog = dialogImage width <$> App.dialogView model
    dialogHeight = maybe 0 Image.imageHeight dialog
    (input, cursor) = inputLine model width
    bodyHeight = max 1 (height - 3 - dialogHeight)
    image =
      Image.vertCat $
        [header model width, body model width bodyHeight]
          <> maybeToList dialog
          <> [statusLine model width, input]
