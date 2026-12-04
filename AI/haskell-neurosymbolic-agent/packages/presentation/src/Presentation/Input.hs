module Presentation.Input
  ( key
  , completed
  , pasted
  , wheel
  ) where

import Data.Char (isControl)
import Data.Foldable (find)
import Data.Maybe (mapMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Graphics.Vty.Input.Events (Key (..), Modifier (MAlt, MCtrl, MMeta, MShift))
import Presentation.Command qualified as Command
import Presentation.Console qualified as Console
import Presentation.Dialog qualified as Dialog
import Presentation.Editor (Editor)
import Presentation.Editor qualified as Editor
import Presentation.Execute qualified as Execute
import Presentation.Layout qualified as Layout
import Presentation.Model
import Presentation.Pane qualified as Pane
import Presentation.PathCompletion qualified as PathCompletion
import Prelude hiding (lines)

remember :: [Text] -> Text -> [Text]
remember history text = case history of
  latest : _ | latest == text -> history
  _ -> text : history

submit :: Model -> (Model, [Action])
submit model =
  Execute.execute
    model
      { editor = Editor.empty
      , recall = Nothing
      , scroll = 0
      , focus = OnInput
      , history
      }
    (Command.parse text)
  where
    text = Editor.contents model.editor
    history
      | Text.null (Text.strip text) = model.history
      | otherwise = remember model.history text

recall :: Model -> Int -> Model
recall model step = case target of
  Just index
    | Just text <- lookup index (zip [0 ..] model.history) ->
        model {recall = Just index, editor = Editor.ofText text}
  _ -> model {recall = Nothing, editor = Editor.empty}
  where
    target = case model.recall of
      Nothing
        | step > 0 -> Just 0
        | otherwise -> Nothing
      Just index
        | index + step < 0 -> Nothing
        | otherwise -> Just (min (index + step) (length model.history - 1))

transcriptHeight :: Model -> Int
transcriptHeight model = case Pane.split model.size model.pane of
  Pane.Below rows -> max 1 (snd model.size - 3 - rows)
  _ -> max 1 (snd model.size - 3)

scroll :: Model -> Int -> Model
scroll model step = model {scroll = max 0 (min limit (model.scroll + step))}
  where
    limit = max 0 (Layout.total model.transcript - transcriptHeight model)

isCtrl :: [Modifier] -> Bool
isCtrl = elem MCtrl

change :: Model -> (Editor -> Editor) -> Model
change model apply = model {editor = apply model.editor, recall = Nothing}

insert :: Char -> Editor -> Editor
insert character current = Editor.insert current character

kill :: Model -> (Editor -> Editor) -> Model
kill model apply
  | Text.null cut = changed
  | otherwise = changed {killed = cut}
  where
    changed = change model apply
    cut = Editor.removed model.editor changed.editor

isMeta :: [Modifier] -> Bool
isMeta = any (`elem` [MAlt, MMeta])

rubout :: Char
rubout = '\DEL'

edit :: Model -> Key -> [Modifier] -> Model
edit model pressed modifiers = case pressed of
  KBS | isMeta modifiers -> kill model Editor.killWordLeft
  KChar character | character == rubout && isMeta modifiers -> kill model Editor.killWordLeft
  KChar 'b' | isMeta modifiers -> change model Editor.wordLeft
  KChar 'f' | isMeta modifiers -> change model Editor.wordRight
  KChar 'd' | isMeta modifiers -> kill model Editor.killWordRight
  KLeft | isMeta modifiers -> change model Editor.wordLeft
  KRight | isMeta modifiers -> change model Editor.wordRight
  KBS -> change model Editor.backspace
  KDel -> change model Editor.delete
  KLeft -> change model Editor.left
  KRight -> change model Editor.right
  KHome -> change model Editor.home
  KEnd -> change model Editor.end
  KChar 'a' | isCtrl modifiers -> change model Editor.home
  KChar 'e' | isCtrl modifiers -> change model Editor.end
  KChar 'b' | isCtrl modifiers -> change model Editor.left
  KChar 'f' | isCtrl modifiers -> change model Editor.right
  KChar 'u' | isCtrl modifiers -> kill model Editor.killToStart
  KChar 'k' | isCtrl modifiers -> kill model Editor.killToEnd
  KChar 'w' | isCtrl modifiers -> kill model Editor.killWord
  KChar 'd' | isCtrl modifiers -> change model Editor.delete
  KChar 't' | isCtrl modifiers -> change model Editor.transpose
  KChar 'y' | isCtrl modifiers -> change model (Editor.yank model.killed)
  KChar '\t' -> change model (insert ' ')
  KChar character | null modifiers -> change model (insert character)
  _ -> model

pasteCharacter :: Char -> Maybe Char
pasteCharacter character
  | character `elem` ['\n', '\r', '\t'] = Just ' '
  | isControl character = Nothing
  | otherwise = Just character

pasted :: Model -> Text -> Model
pasted model text = case dialog model of
  Just (Permission _) -> model
  _ -> change model (\current -> Text.foldl' Editor.insert current cleaned)
  where
    cleaned = Text.pack (mapMaybe pasteCharacter (Text.unpack text))

interrupt :: Model -> (Model, [Action])
interrupt model = case dialog model of
  Just current -> Dialog.cancelDialog model current
  Nothing
    | busy model -> (notice model "Cancelling…", [Cancel])
    | not (Editor.isEmpty model.editor) ->
        (model {editor = Editor.empty, recall = Nothing}, [])
    | otherwise -> (model, [Quit])

page :: Model -> Int
page model = max 1 (transcriptHeight model `div` 2)

dialogRows :: Model -> Int
dialogRows model = maybe 0 (\view -> length view.rows + 2) (Dialog.dialogView model)

wheel :: Model -> Int -> (Int, Int) -> Model
wheel model rows place = case find (Dialog.dialogOverflows model) (pendingOf model) of
  Just pending -> Dialog.scrollDialogLines model pending (negate rows)
  Nothing
    | overPane model (dialogRows model) place -> Console.scrolledLines model rows
    | otherwise -> scroll model rows

modified :: [Modifier] -> Bool
modified = any (`elem` [MShift, MAlt, MMeta, MCtrl])

top :: Model -> Model
top model = scroll model (Layout.total model.transcript)

bottom :: Model -> Model
bottom model = Console.followed model {scroll = 0}

other :: Model -> Focus
other model = case area model of
  OnPane -> OnConversation
  _
    | paned model -> OnPane
    | otherwise -> OnConversation

shown :: Model -> Focus
shown model = case area model of
  OnPane -> OnPane
  _ -> OnConversation

lines :: Focus -> Model -> Int -> Model
lines place model rows = case place of
  OnPane -> Console.scrolledLines model rows
  _ -> scroll model rows

pages :: Focus -> Model -> Int -> Model
pages place model count = case place of
  OnPane -> Console.scrolled model count
  _ -> scroll model (count * page model)

oldest :: Focus -> Model -> Model
oldest place model = case place of
  OnPane -> Console.scrolledLines model (maybe 0 Pane.extent model.pane)
  _ -> top model

newest :: Focus -> Model -> Model
newest place model = case place of
  OnPane -> Console.followed model
  _ -> model {scroll = 0}

next :: Model -> Focus
next model = case area model of
  OnInput -> OnConversation
  OnConversation
    | paned model -> OnPane
    | otherwise -> OnInput
  OnPane -> OnInput

quit :: Model -> (Model, [Action])
quit model = case dialog model of
  Just current -> Dialog.cancelDialog model current
  Nothing
    | busy model -> (notice model "Cancelling…", [Cancel])
    | otherwise -> (model {focus = OnInput}, [])

afterControlX :: Model -> Key -> [Modifier] -> (Model, [Action])
afterControlX model pressed modifiers = case pressed of
  KChar 'o' | null modifiers -> (model {focus = next model}, [])
  KChar 'c' | isCtrl modifiers -> (model, [Quit])
  KChar character
    | null modifiers && character `elem` ['0', '1'] && paned model ->
        (Console.toggle model {focus = OnInput}, [])
  _ -> (model, [])

completed :: Model -> Text -> [Text] -> Model
completed model partial names
  | PathCompletion.typed (Editor.contents model.editor) /= Just partial = model
  | otherwise = case PathCompletion.apply partial names of
      PathCompletion.NoMatch -> notice model "No matching directory."
      PathCompletion.Filled path -> filled path
      PathCompletion.Narrowed path found -> notice (filled path) (PathCompletion.listing found)
  where
    filled path = model {editor = Editor.ofText (PathCompletion.line path), recall = Nothing}

key :: Model -> Key -> [Modifier] -> (Model, [Action])
key model pressed modifiers = case model.chord of
  ControlX -> afterControlX cleared pressed modifiers
  MetaNext -> dispatch cleared pressed (MMeta : modifiers)
  NoChord -> dispatch model pressed modifiers
  where
    cleared = model {chord = NoChord}

printable :: Key -> [Modifier] -> Bool
printable pressed modifiers = case pressed of
  KChar character -> null modifiers && character /= '\t'
  _ -> False

dispatch :: Model -> Key -> [Modifier] -> (Model, [Action])
dispatch model pressed modifiers = case (pressed, dialog model) of
  (KChar 'x', _) | isCtrl modifiers -> (model {chord = ControlX}, [])
  (KEsc, Nothing) -> (model {chord = MetaNext}, [])
  (KChar 'g', _) | isCtrl modifiers -> quit model
  (KChar 'c', _) | isCtrl modifiers -> interrupt model
  (KChar 'd', Nothing)
    | isCtrl modifiers && typing && Editor.isEmpty model.editor && not (busy model) ->
        (model, [Quit])
  (KPageUp, _) | Just pending <- overflowing -> (Dialog.scrollDialog model pending (-1), [])
  (KPageDown, _) | Just pending <- overflowing -> (Dialog.scrollDialog model pending 1, [])
  (KChar 'v', _)
    | isCtrl modifiers && not (isMeta modifiers)
    , Just pending <- overflowing ->
        (Dialog.scrollDialog model pending 1, [])
  (KChar 'v', _)
    | isMeta modifiers && not (isCtrl modifiers)
    , Just pending <- overflowing ->
        (Dialog.scrollDialog model pending (-1), [])
  (KChar 'v', _) | isCtrl modifiers && isMeta modifiers -> (pages (other model) model (-1), [])
  (KChar 'V', _) | isCtrl modifiers && isMeta modifiers -> (pages (other model) model 1, [])
  (KChar 'v', _) | isCtrl modifiers -> (pages (shown model) model (-1), [])
  (KChar 'v', _) | isMeta modifiers -> (pages (shown model) model 1, [])
  (KChar '<', _) | isMeta modifiers -> (oldest (shown model) model, [])
  (KChar '>', _) | isMeta modifiers -> (newest (shown model) model, [])
  (KChar 'l', _) | isCtrl modifiers -> (bottom model, [])
  (KPageUp, _) | modified modifiers -> (pages (other model) model 1, [])
  (KPageDown, _) | modified modifiers -> (pages (other model) model (-1), [])
  (KUp, _) | isMeta modifiers -> (lines (other model) model 1, [])
  (KDown, _) | isMeta modifiers -> (lines (other model) model (-1), [])
  (KPageUp, _) -> (pages (shown model) model 1, [])
  (KPageDown, _) -> (pages (shown model) model (-1), [])
  (KHome, Nothing) | resting -> (oldest (shown model) model, [])
  (KEnd, Nothing) | resting -> (bottom model, [])
  (KChar 'p', Nothing) | isCtrl modifiers -> (upward, [])
  (KChar 'n', Nothing) | isCtrl modifiers -> (downward, [])
  (KUp, Nothing) -> (upward, [])
  (KDown, Nothing) -> (downward, [])
  (_, Just (Permission request)) -> Dialog.permissionKey model request pressed modifiers
  (KEsc, Just current@Questions {}) -> Dialog.cancelDialog model current
  (KEnter, Just Questions {remaining, answers}) -> Dialog.answerQuestion model remaining answers
  (KEnter, Nothing)
    | typing -> submit model
    | otherwise -> (model {focus = OnInput}, [])
  (KChar '\t', Nothing)
    | null modifiers
    , Just partial <- PathCompletion.typed (Editor.contents model.editor) ->
        (model, [CompleteDirectory partial])
  _
    | typing -> (edit model pressed modifiers, [])
    | printable pressed modifiers -> (edit model {focus = OnInput} pressed modifiers, [])
    | otherwise -> (model, [])
  where
    overflowing = find (Dialog.dialogOverflows model) (pendingOf model)
    typing = area model == OnInput
    resting = not typing || Editor.isEmpty model.editor
    upward
      | typing = recall model 1
      | otherwise = lines (shown model) model 1
    downward
      | typing = recall model (-1)
      | otherwise = lines (shown model) model (-1)
