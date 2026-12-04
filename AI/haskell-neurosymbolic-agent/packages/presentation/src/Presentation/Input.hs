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

edit :: Model -> Key -> [Modifier] -> Model
edit model pressed modifiers = case pressed of
  KBS -> change model Editor.backspace
  KDel -> change model Editor.delete
  KLeft -> change model Editor.left
  KRight -> change model Editor.right
  KHome -> change model Editor.home
  KEnd -> change model Editor.end
  KChar 'a' | isCtrl modifiers -> change model Editor.home
  KChar 'e' | isCtrl modifiers -> change model Editor.end
  KChar 'u' | isCtrl modifiers -> change model Editor.killToStart
  KChar 'k' | isCtrl modifiers -> change model Editor.killToEnd
  KChar 'w' | isCtrl modifiers -> change model Editor.killWord
  KChar 'd' | isCtrl modifiers -> change model Editor.delete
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
dialogRows model = maybe 0 (\shown -> length shown.rows + 2) (Dialog.dialogView model)

wheel :: Model -> Int -> (Int, Int) -> Model
wheel model rows place = case find (Dialog.dialogOverflows model) (pendingOf model) of
  Just pending -> Dialog.scrollDialogLines model pending (negate rows)
  Nothing
    | overPane model (dialogRows model) place -> Console.scrolledLines model rows
    | otherwise -> scroll model rows

modified :: [Modifier] -> Bool
modified = any (`elem` [MShift, MAlt, MMeta, MCtrl])

sideways :: [Modifier] -> Bool
sideways = any (`elem` [MAlt, MMeta])

top :: Model -> Model
top model = scroll model (Layout.total model.transcript)

bottom :: Model -> Model
bottom model = Console.followed model {scroll = 0}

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
key model pressed modifiers = case (pressed, dialog model) of
  (KChar 'c', _) | isCtrl modifiers -> interrupt model
  (KChar 'd', Nothing)
    | isCtrl modifiers && Editor.isEmpty model.editor && not (busy model) -> (model, [Quit])
  (KPageUp, _) | Just pending <- overflowing -> (Dialog.scrollDialog model pending (-1), [])
  (KPageDown, _) | Just pending <- overflowing -> (Dialog.scrollDialog model pending 1, [])
  (KPageUp, _) | modified modifiers && paned -> (Console.scrolled model 1, [])
  (KPageDown, _) | modified modifiers && paned -> (Console.scrolled model (-1), [])
  (KUp, _) | sideways modifiers && paned -> (Console.scrolledLines model 1, [])
  (KDown, _) | sideways modifiers && paned -> (Console.scrolledLines model (-1), [])
  (KPageUp, _) -> (scroll model (page model), [])
  (KPageDown, _) -> (scroll model (negate (page model)), [])
  (KHome, Nothing) | resting -> (top model, [])
  (KEnd, Nothing) | resting -> (bottom model, [])
  (KChar 'b', _) | isCtrl modifiers && paned -> (Console.scrolled model 1, [])
  (KChar 'f', _) | isCtrl modifiers && paned -> (Console.scrolled model (-1), [])
  (_, Just (Permission request)) -> Dialog.permissionKey model request pressed modifiers
  (KEsc, Just current@Questions {}) -> Dialog.cancelDialog model current
  (KEnter, Just Questions {remaining, answers}) -> Dialog.answerQuestion model remaining answers
  (KEnter, Nothing) -> submit model
  (KChar '\t', Nothing)
    | null modifiers
    , Just partial <- PathCompletion.typed (Editor.contents model.editor) ->
        (model, [CompleteDirectory partial])
  (KUp, Nothing) -> (recall model 1, [])
  (KDown, Nothing) -> (recall model (-1), [])
  _ -> (edit model pressed modifiers, [])
  where
    overflowing = find (Dialog.dialogOverflows model) (pendingOf model)
    paned = Pane.split model.size model.pane /= Pane.Whole
    resting = Editor.isEmpty model.editor
