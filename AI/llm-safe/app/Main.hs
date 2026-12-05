{-# LANGUAGE OverloadedStrings #-}

module Main
  ( main
  ) where

import Brick qualified as B
import Brick.BChan qualified as BChan
import Brick.Widgets.Border qualified as Border
import Brick.Widgets.Border.Style qualified as BS
import Brick.Widgets.Edit qualified as Edit

import Configuration.Dotenv qualified as Dotenv

import Control.Concurrent (forkIO)
import Control.Monad (void, when)
import Control.Monad.IO.Class (liftIO)

import Graphics.Vty qualified as Vty
import Graphics.Vty.CrossPlatform qualified as VtyCross

import LlmSafe
  ( consensusPipeline
  , defaultConfig
  , distributionAnalysisPipeline
  , populationPipeline
  )
import LlmSafe.Types (LlmConfig (..), LlmError, renderLlmError)


data Name = CityInputField | LogViewport
  deriving (Eq, Ord, Show)

data PipelineMode = SingleCall | ConsensusCall | DistributionAnalysis
  deriving (Eq, Show)

data AppEvent = LogMsg String
              | Done (Either LlmError String)

data AppState = AppState
  { _cityEdit  :: Edit.Editor String Name
  , _pipeMode  :: PipelineMode
  , _logs      :: [String]
  , _running   :: Bool
  , _llmConfig :: LlmConfig
  , _eventChan :: BChan.BChan AppEvent
  , _focused   :: Name
  }


initialState :: LlmConfig -> BChan.BChan AppEvent -> AppState
initialState cfg ch =
  AppState
    { _cityEdit = Edit.editor CityInputField (Just 1) "서울"
    , _pipeMode = SingleCall
    , _logs = ["[준비] 도시명을 입력하고 Enter를 누르세요."]
    , _running = False
    , _llmConfig = cfg
    , _eventChan = ch
    , _focused = CityInputField
    }


tuiApp :: B.App AppState AppEvent Name
tuiApp =
  B.App
    { B.appDraw = drawUI
    , B.appChooseCursor = B.showFirstCursor
    , B.appHandleEvent = handleEvent
    , B.appStartEvent = pure ()
    , B.appAttrMap = const theAttrMap
    }


drawUI :: AppState -> [B.Widget Name]
drawUI st = [ui]
  where
    ui =
      B.withBorderStyle BS.unicodeRounded
        $ Border.borderWithLabel
          (B.str "[ LLM 비결정성 관리 — Haskell 타입 안전성 ]")
        $ B.vBox
          [ inputSection
          , Border.hBorder
          , logSection
          , Border.hBorder
          , helpBar
          ]

    inputSection =
      B.padAll 1 $
        B.vBox
          [ B.hBox
              [ B.str "파이프라인 : "
              , modeBtn SingleCall "단일 호출(1회)"
              , B.str "    "
              , modeBtn
                  ConsensusCall
                  ("합의 기반(" <> show (configConsensusCount (_llmConfig st)) <> "회)")
              , B.str "    "
              , modeBtn
                  DistributionAnalysis
                  ("분포 분석(" <> show (configConsensusCount (_llmConfig st)) <> "회)")
              ]
          , B.str " "
          , B.hBox
              [ B.str "도시명     : "
              , B.hLimit 40 $
                  Edit.renderEditor
                    (B.str . unlines)
                    (_focused st == CityInputField)
                    (_cityEdit st)
              ]
          ]

    modeBtn m label = B.str (icon <> label)
      where
        icon
          | _pipeMode st == m = "[●] "
          | otherwise = "[ ] "

    logSection =
      B.padLeftRight 1
        $ B.viewport LogViewport B.Vertical
        $ B.vBox (map B.str (_logs st))

    helpBar =
      B.padLeftRight 1 $
        B.hBox
          [ statusWidget
          , sep
          , B.withAttr keyAttr (B.str "Tab:전환")
          , sep
          , B.withAttr keyAttr (B.str "Space:모드변경")
          , sep
          , B.withAttr keyAttr (B.str "Esc:종료")
          ]

    statusWidget
      | _running st = B.withAttr runningAttr (B.str "⟳ 실행 중...")
      | otherwise = B.withAttr keyAttr (B.str "Enter:실행")

    sep = B.str "  │  "


runningAttr, keyAttr :: B.AttrName
runningAttr = B.attrName "running"
keyAttr = B.attrName "key"

theAttrMap :: B.AttrMap
theAttrMap =
  B.attrMap
    Vty.defAttr
    [ (runningAttr, Vty.withForeColor Vty.defAttr Vty.yellow)
    , (keyAttr, Vty.withForeColor Vty.defAttr Vty.cyan)
    , (Edit.editFocusedAttr, Vty.withStyle Vty.defAttr Vty.reverseVideo)
    ]


handleEvent :: B.BrickEvent Name AppEvent -> B.EventM Name AppState ()
handleEvent ev = case ev of
  B.AppEvent (LogMsg msg) -> do
    B.modify $ \st -> st {_logs = _logs st ++ [msg]}
    B.vScrollToEnd (B.viewportScroll LogViewport)

  B.AppEvent (Done result) -> do
    let line = case result of
          Right s -> "✓ 완료: " <> s
          Left e  -> "✗ 실패: " <> renderLlmError e
    B.modify $ \st ->
      st
        { _running = False
        , _logs = _logs st ++ [line, replicate 50 '─']
        }
    B.vScrollToEnd (B.viewportScroll LogViewport)

  B.VtyEvent (Vty.EvKey Vty.KEsc []) -> B.halt
  B.VtyEvent (Vty.EvKey (Vty.KChar '\t') []) ->
    B.modify $ \st ->
      st
        { _focused = case _focused st of
            CityInputField -> LogViewport
            LogViewport    -> CityInputField
        }
  B.VtyEvent (Vty.EvKey (Vty.KChar ' ') []) -> do
    st <- B.get
    when (_focused st == LogViewport) $
      B.modify $ \s ->
        s
          { _pipeMode = case _pipeMode s of
              SingleCall           -> ConsensusCall
              ConsensusCall        -> DistributionAnalysis
              DistributionAnalysis -> SingleCall
          }

  B.VtyEvent (Vty.EvKey Vty.KEnter []) -> do
    st <- B.get
    when (_focused st == CityInputField && not (_running st)) runPipeline

  B.VtyEvent (Vty.EvKey Vty.KUp []) -> do
    st <- B.get
    when (_focused st == LogViewport) $
      B.vScrollBy (B.viewportScroll LogViewport) (-3)
  B.VtyEvent (Vty.EvKey Vty.KDown []) -> do
    st <- B.get
    when (_focused st == LogViewport) $
      B.vScrollBy (B.viewportScroll LogViewport) 3

  _ -> do
    st <- B.get
    when (_focused st == CityInputField) $ do
      newEd <- B.nestEventM' (_cityEdit st) (Edit.handleEditorEvent ev)
      B.modify $ \s -> s {_cityEdit = newEd}


runPipeline :: B.EventM Name AppState ()
runPipeline = do
  st <- B.get
  let cityName = concat (Edit.getEditContents (_cityEdit st))
      ch = _eventChan st
      cfg = _llmConfig st
      mode = _pipeMode st
      logger = BChan.writeBChan ch . LogMsg
  B.modify $ \s ->
    s
      { _running = True
      , _logs =
          _logs s
            ++ [ replicate 50 '─'
               , "▶ 도시: " <> cityName <> "  모드: " <> showMode cfg mode
               ]
      }
  liftIO $ void $ forkIO $ do
    result <- case mode of
      SingleCall -> populationPipeline cfg logger cityName
      ConsensusCall -> consensusPipeline cfg logger (configConsensusCount cfg) cityName
      DistributionAnalysis -> distributionAnalysisPipeline cfg logger (configConsensusCount cfg) cityName
    BChan.writeBChan ch (Done result)

showMode :: LlmConfig -> PipelineMode -> String
showMode _ SingleCall             = "단일 호출(1회)"
showMode cfg ConsensusCall        = "합의 기반(" <> show (configConsensusCount cfg) <> "회)"
showMode cfg DistributionAnalysis = "분포 분석(" <> show (configConsensusCount cfg) <> "회)"


main :: IO ()
main = do
  Dotenv.loadFile Dotenv.defaultConfig
  config <- defaultConfig
  ch <- BChan.newBChan 20
  let buildVty = VtyCross.mkVty Vty.defaultConfig
  initialVty <- buildVty
  void $ B.customMain initialVty buildVty (Just ch) tuiApp (initialState config ch)
