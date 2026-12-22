{-# LANGUAGE OverloadedStrings #-}

module Hfm.Tui.UI
  ( drawUI
  ) where

import Brick
import Brick.Widgets.Border (border, borderWithLabel)
import Brick.Widgets.Center (centerLayer)
import Brick.Widgets.List (list, listMoveTo, renderList)
import Brick.Widgets.List qualified

import Data.Text qualified as T
import Data.Vector qualified as Vec

import Hfm.Application.State
import Hfm.Domain.Entry (Entry (..), EntryKind (..))
import Hfm.Domain.Selection
import Hfm.Domain.Theme (themeName)
import Hfm.Tui.I18n (renderStatus, translate)
import Hfm.Tui.Layout (prepareLayout, viewerHelpLines)
import Hfm.Tui.Name
import Hfm.Tui.Text (expandTabs, safeTxt)

drawUI :: AppState -> [Widget Name]
drawUI state =
  let st = prepareLayout state
      screen = withAttr (attrName "default") $ padRight Max $ padBottom Max $ case stMode st of
        ViewFile path content offset -> renderViewer st path content offset
        _                            -> renderManager st
  in case stThemePicker st of
    Just choices -> [renderThemePicker st choices, screen]
    Nothing      -> [screen]

renderThemePicker :: AppState -> Selection Theme -> Widget Name
renderThemePicker st choices = centerLayer $
  hLimit (max 1 (min 54 (fst (stTerminalSize st) - 2))) $
  vLimit (max 1 (min (length (selectionItems choices) + 5) (snd (stTerminalSize st) - 2))) $
  withAttr (attrName "active") $
  borderWithLabel (safeTxt (translate (stLanguage st) "테마 선택")) $
  vBox
    [ renderList drawTheme True entries
    , withAttr (attrName "input") $ txtWrap (translate (stLanguage st) "미리보기: " <> maybe "" (themeName . snd) (selectedElement choices))
    , withAttr (attrName "keys") $ txtWrap help
    ]
  where
    entries = maybe base (`listMoveTo` base) (selectionIndex choices)
    base = list ThemeList (Vec.imap (,) (selectionItems choices)) 1
    drawTheme selected (i, theme) = withAttr (attrName selectedAttr) $
      safeTxt (T.justifyRight 2 ' ' (T.pack (show (i + 1))) <> " " <> marker <> themeName theme)
      where
        selectedAttr
          | selected = "selected"
          | otherwise = "active"
        marker
          | theme == stTheme st = "* "
          | otherwise = "  "
    help
      | stKeySequence st == ControlXPrefix = translate (stLanguage st) "C-x: C-c 종료  k 닫기  C-g 명령 취소"
      | otherwise = translate (stLanguage st) "↑/↓ C-p/n 이동  1-9 선택  RET 적용  Esc/C-g 취소"

renderManager :: AppState -> Widget Name
renderManager st = vBox
  [ withAttr (attrName "header") $ padLeftRight 1 $ safeTxt (translate (stLanguage st) "hfm  |  파일 관리자" <> "  |  " <> translate (stLanguage st) "F2 한국어" <> "  |  " <> translate (stLanguage st) "F3 테마" <> "  |  " <> translate (stLanguage st) "F4 편집기")
  , renderInput st
  , hBox [renderPanel st LeftSide (stLeft st) leftWidth, renderPanel st RightSide (stRight st) rightWidth]
  , renderStatusBar st
  , withAttr (attrName "keys") $ padLeftRight 1 $ safeTxt $ navigationHelp st
  ]
  where
    width = fst (stTerminalSize st)
    leftWidth = max 1 (width `div` 2)
    rightWidth = max 1 (width - leftWidth)

navigationHelp :: AppState -> T.Text
navigationHelp st
  | stKeySequence st == ControlXPrefix && stMode st == Browse =
      translate (stLanguage st) "C-x: C-c 종료  o 패널  C-f 열기  k 닫기  C-g 취소"
  | stKeySequence st == ControlXPrefix =
      translate (stLanguage st) "C-x: C-c 종료  k 닫기  C-g 명령 취소"
  | otherwise = case stMode st of
      Search -> translate (stLanguage st) "C-s/r 다음/이전  C-p/n 이동  C-v/M-v 페이지  C-g 취소"
      Prompt {} -> translate (stLanguage st) "C-a/e 처음/끝  C-b/f 문자  M-b/f 단어  C-k/M-d 삭제"
      EditorPrompt {} -> translate (stLanguage st) "실행 파일 이름/전체 경로만 입력 (인자 제외). 비우면 환경 변수/기본 편집기 사용"
      ConfirmDelete -> translate (stLanguage st) "y 삭제  n/C-g 취소"
      _ -> translate (stLanguage st) "C-p/n 이동  C-v/M-v 페이지  M-</> 처음/끝  C-x o 패널  C-x C-c 종료"

renderInput :: AppState -> Widget Name
renderInput st = withAttr (attrName "input") $ padLeftRight 1 $ safeTxt $ case stMode st of
  Browse -> translate (stLanguage st) "C-s 검색  RET 열기  v 보기  e 편집  C 복사  R 이동  r 이름  n/N 파일/폴더  D 삭제  ! 명령"
  Search -> translate (stLanguage st) "검색: " <> markInputCursor st (panelSearch (activePanel st)) <> translate (stLanguage st) "  (RET 적용, C-g 취소)"
  Prompt Copy value -> translate (stLanguage st) "복사 대상: " <> markInputCursor st value <> translate (stLanguage st) "  (RET 실행, C-g 취소)"
  Prompt Move value -> translate (stLanguage st) "이동/새 이름: " <> markInputCursor st value <> translate (stLanguage st) "  (RET 실행, C-g 취소)"
  Prompt Rename value -> translate (stLanguage st) "새 이름: " <> markInputCursor st value <> translate (stLanguage st) "  (RET 실행, C-g 취소)"
  Prompt Mkdir value -> translate (stLanguage st) "새 폴더: " <> markInputCursor st value <> translate (stLanguage st) "  (RET 생성, C-g 취소)"
  Prompt Mkfile value -> translate (stLanguage st) "새 파일: " <> markInputCursor st value <> translate (stLanguage st) "  (RET 생성, C-g 취소)"
  Prompt Command value -> translate (stLanguage st) "명령어: " <> markInputCursor st value <> translate (stLanguage st) "  (RET 실행, C-g 취소)"
  EditorPrompt value -> translate (stLanguage st) "편집기: " <> markInputCursor st value <> translate (stLanguage st) "  (RET 저장, C-g 취소)"
  ConfirmDelete -> translate (stLanguage st) "삭제 확인: " <> maybe "" (T.pack . entryName) (selectedEntry st) <> translate (stLanguage st) "  (하위 내용 포함, y 삭제, 다른 키 취소)"
  ViewFile {} -> ""

markInputCursor :: AppState -> T.Text -> T.Text
markInputCursor st value =
  let cursor = stInputCursor st
  in T.take cursor value <> "_" <> T.drop cursor value

renderPanel :: AppState -> Side -> Panel -> Int -> Widget Name
renderPanel st side panel width =
  hLimit width $ vLimit (max 1 (snd (stTerminalSize st) - 4)) $
    withAttr (attrName panelAttr) $
      borderWithLabel (safeTxt (T.pack (panelPath panel))) $
        renderList drawEntry (stActive st == side) (brickList side panel)
  where
    panelAttr
      | stActive st == side = "active"
      | otherwise = "inactive"
    drawEntry isSelected entry =
      let prefix = case entryKind entry of
            Parent       -> "↑ "
            Directory    -> "/ "
            SymbolicLink -> "@ "
            RegularFile  -> "  "
            Special      -> "! "
          suffix = case entryKind entry of
            RegularFile -> "  "
            Special     -> "! " <> T.pack (show (entrySize entry))
            _           -> ""
          entryAttr
            | isSelected && stActive st == side = "selected"
            | isSelected = "selectedInactive"
            | stActive st == side = "active"
            | otherwise = "inactive"
      in withAttr (attrName entryAttr) $
           safeTxt (prefix <> T.pack (entryName entry) <> suffix)

brickList :: Side -> Panel -> Brick.Widgets.List.List Name Entry
brickList side panel =
  let selected = panelEntries panel
      listName = case side of
        LeftSide  -> LeftList
        RightSide -> RightList
      entries = list listName (selectionItems selected) 1
  in maybe entries (`listMoveTo` entries) (selectionIndex selected)

renderStatusBar :: AppState -> Widget Name
renderStatusBar st = withAttr (attrName "status") $ padLeftRight 1 $ safeTxt $
  let panel = activePanel st
      count = Vec.length (selectionItems (panelEntries panel))
      position = maybe 0 ((+ 1) . fst) (selectedElement (panelEntries panel))
      hidden
        | stShowHidden st = translate (stLanguage st) "보임"
        | otherwise = translate (stLanguage st) "숨김"
      -- Show the shortcut only where it works.
      hiddenLabel = case (stMode st, stThemePicker st) of
        (Browse, Nothing) -> "  숨김 파일(M-o): "
        _                 -> "  숨김 파일: "
  in T.pack (show position) <> "/" <> T.pack (show count) <> translate (stLanguage st) hiddenLabel <> hidden <> "  |  " <> renderStatus (stLanguage st) (stStatus st) <> "  |  " <> themeName (stTheme st)

renderViewer :: AppState -> FilePath -> T.Text -> Int -> Widget Name
renderViewer st path content offset =
  vBox
    [ withAttr (attrName "header") $ padRight Max $ padLeftRight 1 $ safeTxt (translate (stLanguage st) "F2 한국어" <> "  |  " <> translate (stLanguage st) "F3 테마" <> "  |  " <> translate (stLanguage st) "보기: " <> T.pack path)
    , vLimit bodyHeight $ border $ padRight Max $ padBottom Max $ vBox $
        map renderLine $ take (viewerContentHeight st) $ drop (clampViewerOffset st content offset) (T.lines content)
    , vLimit (max 0 (height - 1)) $ withAttr (attrName "keys") $ padRight Max $ padLeftRight 1 $
        vBox (map safeTxt helpLines)
    ]
  where
    height = snd (stTerminalSize st)
    helpLines = viewerHelpLines st
    bodyHeight = max 0 (height - 1 - length helpLines)
    renderLine line = safeTxt $ case expandTabs line of
      ""       -> " "
      expanded -> expanded
