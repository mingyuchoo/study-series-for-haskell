module TodoView
  ( TodoWenv
  , TodoNode
  , buildUI
  , todoDeleteKey
  , todoEditKey
  , todoRowKey
  , todoTheme
  )
where

import Control.Lens
import Data.Text (Text)
import Monomer
import Monomer.Lens qualified as L
import TextShow (showt)
import TodoTypes

type TodoWenv = WidgetEnv TodoModel TodoEvt

type TodoNode = WidgetNode TodoModel TodoEvt

paper, surface, ink, muted, hairline, fieldBorder, primary, pressed :: Color
paper = rgbHex "#f6f5f4"
surface = rgbHex "#ffffff"
ink = rgbHex "#000000"
muted = rgbHex "#615d59"
hairline = rgbHex "#e6e6e6"
fieldBorder = rgbHex "#dddddd"
primary = rgbHex "#0075de"
pressed = rgbHex "#005bab"

todoTheme :: Theme
todoTheme =
  lightTheme
    & L.clearColor .~ paper
    & L.basic . L.dropdownItemStyle .~ dropdownItem
    & L.basic . L.dropdownItemSelectedStyle .~ dropdownSelected
    & L.hover . L.dropdownItemStyle .~ (dropdownItem <> bgColor paper)
    & L.hover . L.dropdownItemSelectedStyle .~ dropdownSelected
    & L.basic . L.dropdownListStyle .~ mconcat [bgColor surface, border 1 hairline, radius 4]
    & L.basic . L.shadowColor .~ (ink & L.a .~ 0.05)
  where
    dropdownItem = mconcat [textFont "Regular", textSize 15, textColor ink, bgColor surface, padding 8]
    dropdownSelected = dropdownItem <> mconcat [bgColor paper, textColor pressed]

buildUI :: TodoWenv -> TodoModel -> TodoNode
buildUI _ model = zstack (workspace : editLayerVisible : deleteLayer)
  where
    items = model ^. todos
    isEditing = case model ^. action of
      TodoAdding -> True
      TodoEditing _ -> True
      _ -> False

    workspace =
      box_ [alignTop] $
        vstack
          [ hstack
              [ vstack
                  [ label "Tasks" `styleBasic` heading 40 (-1)
                  , gap 4
                  , label (taskCount items) `styleBasic` [textSize 14, textColor muted]
                  ]
              , filler
              , box (primaryButton "New task" TodoNew `nodeKey` "todoNew")
              ]
          , gap 24
          , vscroll (taskList items)
          ]
          `styleBasic` [maxWidth 1080, paddingH 24, paddingV 32]

    editLayer =
      modal $
        animSlideOut_
          [slideTop, duration 160, onFinished TodoHideEditDone]
          (animSlideIn_ [slideTop, duration 160] (todoEditor model) `nodeKey` "animEditIn")
          `nodeKey` "animEditOut"

    deleteLayer = case model ^. action of
      TodoConfirmingDelete idx todo -> [modal (deleteDialog idx todo)]
      _ -> []

    editLayerVisible = editLayer `nodeVisible` isEditing

taskCount :: [Todo] -> Text
taskCount items = case length items of
  1 -> "1 task"
  count -> showt count <> " tasks"

taskList :: [Todo] -> TodoNode
taskList [] =
  box_ [alignTop] $
    vstack
      [ label "No tasks yet" `styleBasic` heading 22 (-0.25)
      , gap 8
      , label_ "Create a task to get started." [multiline]
          `styleBasic` [textSize 16, textColor muted]
      ]
      `styleBasic` [maxWidth 1080, bgColor paper, border 1 hairline, radius 16, padding 32]
taskList items =
  vstack (zipWith3 todoRow [0 ..] (False : repeat True) items)
    `styleBasic` [bgColor surface, border 1 hairline, radius 12, paddingV 4]

todoRowKey, todoEditKey, todoDeleteKey :: Todo -> Text
todoRowKey todo = "todoRow" <> showt (todo ^. todoId)
todoEditKey todo = todoRowKey todo <> "Edit"
todoDeleteKey todo = todoRowKey todo <> "Delete"

todoRow :: Int -> Bool -> Todo -> TodoNode
todoRow idx hasDivider todo =
  animFadeOut_ [onFinished (TodoDelete idx todo)] row `nodeKey` todoRowKey todo
  where
    completed = todo ^. status == Done
    descriptionColor
      | completed = muted
      | otherwise = ink
    row =
      hstack
        [ vstack
            [ hstack
                [ labelS (todo ^. todoType) `styleBasic` [textColor muted, textSize 14]
                , gap 8
                , statusBadge completed
                ]
            , gap 4
            , label_ (todo ^. description) [multiline, ellipsis, maxLines 2]
                `styleBasic` [ maxWidth 1080
                             , height 40
                             , textSize 16
                             , textColor descriptionColor
                             , textThroughline_ completed
                             ]
            ]
        , gap 8
        , box (utilityButton "Edit" (TodoEdit idx todo) `nodeKey` todoEditKey todo)
        , gap 8
        , box (utilityButton "Delete" (TodoDeleteBegin idx todo) `nodeKey` todoDeleteKey todo)
        ]
        `styleBasic` [height 80, paddingH 16, paddingV 8, styleIf hasDivider (borderT 1 hairline)]

statusBadge :: Bool -> TodoNode
statusBadge completed =
  hstack
    [ box (gap 6 `styleBasic` [height 6, radius 3, bgColor dot])
    , gap 4
    , label caption `styleBasic` [textFont "Medium", textSize 12, textColor muted]
    ]
    `styleBasic` [bgColor paper, radius 9999, paddingV 4, paddingH 8]
  where
    (caption, dot)
      | completed = ("Done", rgbHex "#1aae39")
      | otherwise = ("Pending", rgbHex "#a39e98")

todoEditor :: TodoModel -> TodoNode
todoEditor model =
  keystroke [("Esc", TodoCancel)] $
    dialogCard
      title
      ( vstack
          [ field "Task" taskInput
          , gap 16
          , hgrid
              [ field "Type" (inputStyle (textDropdownS (activeTodo . todoType) todoTypes))
                  `styleBasic` [paddingR 8]
              , field "Status" (inputStyle (textDropdownS (activeTodo . status) todoStatuses))
                  `styleBasic` [paddingL 8]
              ]
          ]
      )
      ( hstack
          [ utilityButton "Cancel" TodoCancel
          , gap 8
          , primaryButton saveLabel saveAction `nodeEnabled` valid
          ]
      )
  where
    taskInput =
      keystroke [("Enter", saveAction) | valid] $
        inputStyle (textField (activeTodo . description)) `nodeKey` "todoDesc"
    valid = model ^. activeTodo . description /= ""
    (title, saveLabel, saveAction) = case model ^. action of
      TodoEditing idx -> ("Edit task", "Save", TodoSave idx)
      _ -> ("New task", "Add", TodoAdd)

deleteDialog :: Int -> Todo -> TodoNode
deleteDialog idx todo =
  keystroke [("Esc", TodoCancelDelete)] $
    dialogCard
      "Delete task?"
      ( label_ ("Delete “" <> (todo ^. description) <> "”?") [multiline, ellipsis, maxLines 4]
          `styleBasic` [maxWidth 432, textSize 16, textColor muted, textSpaceV 4]
      )
      ( hstack
          [ utilityButton "Cancel" TodoCancelDelete `nodeKey` "cancelDelete"
          , gap 8
          , utilityButton "Delete" (TodoConfirmDelete idx todo)
          ]
      )

modal :: TodoNode -> TodoNode
modal content =
  box (boxShadow_ [radius 12] content)
    `styleBasic` [bgColor (ink & L.a .~ 0.18), padding 16]

dialogCard :: Text -> TodoNode -> TodoNode -> TodoNode
dialogCard title content buttons =
  vstack
    [ label title `styleBasic` heading 26 (-0.625)
    , gap 24
    , content
    , gap 24
    , box_ [alignRight] buttons
    ]
    `styleBasic` [maxWidth 480, bgColor surface, border 1 hairline, radius 16, padding 24]

field :: Text -> TodoNode -> TodoNode
field caption control =
  vstack
    [ label caption `styleBasic` [textSize 15, textColor ink]
    , gap 8
    , control
    ]

inputStyle :: TodoNode -> TodoNode
inputStyle control =
  control
    `styleBasic` [ textSize 15
                 , textColor ink
                 , fgColor muted
                 , bgColor surface
                 , border 1 fieldBorder
                 , radius 4
                 , padding 6
                 , height 44
                 ]
    `styleHover` [bgColor surface, border 1 fieldBorder]
    `styleFocus` [bgColor surface, border 1 primary]
    `styleFocusHover` [bgColor surface, border 1 primary]
    `styleActive` [bgColor surface, border 1 primary]

primaryButton :: Text -> TodoEvt -> TodoNode
primaryButton caption event =
  mainButton caption event
    `styleBasic` ( buttonText
                     <> [bgColor primary, textColor surface, border 2 primary, radius 9999, paddingH 16]
                 )
    `styleHover` [bgColor primary, border 2 primary, textColor surface]
    `styleFocus` [bgColor pressed, border 2 primary, textColor surface]
    `styleFocusHover` [bgColor pressed, border 2 primary, textColor surface]
    `styleActive` [bgColor pressed, border 2 pressed, textColor surface]
    `styleDisabled` [bgColor paper, border 2 hairline, textColor muted]

utilityButton :: Text -> TodoEvt -> TodoNode
utilityButton caption event =
  button caption event
    `styleBasic` (buttonText <> [bgColor surface, textColor ink, border 1 hairline, radius 8, paddingH 14])
    `styleHover` [bgColor paper, border 1 hairline, textColor ink]
    `styleFocus` [bgColor surface, border 1 primary, textColor ink]
    `styleFocusHover` [bgColor paper, border 1 primary, textColor ink]
    `styleActive` [bgColor paper, border 1 pressed, textColor ink]

buttonText :: [StyleState]
buttonText = [textFont "Medium", textSize 16, height 44]

heading :: Double -> Double -> [StyleState]
heading size tracking = [textFont "Bold", textSize size, textSpaceH tracking, textColor ink]

gap :: Double -> TodoNode
gap size = spacer_ [width size]
