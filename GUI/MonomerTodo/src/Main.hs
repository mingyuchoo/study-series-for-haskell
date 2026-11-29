{-# LANGUAGE BinaryLiterals #-}
{-# LANGUAGE FlexibleContexts #-}
{-# LANGUAGE ScopedTypeVariables #-}

module Main
where

import Control.Lens
import Control.Monad (filterM, when)
import Control.Monad.IO.Class

import Data.Default
import Data.Maybe (fromMaybe, listToMaybe)
import Data.Text (Text)
import Data.Text qualified as T

import Monomer

import System.Directory
  ( createDirectoryIfMissing
  , doesDirectoryExist
  , getAppUserDataDirectory
  , getCurrentDirectory
  )
import System.Environment (getExecutablePath)
import System.FilePath (takeDirectory, (</>))
import System.IO (BufferMode (NoBuffering), hSetBuffering, stdout)

import TodoLogic

import TodoRepo

import TodoRepoSqlite

import TodoTypes
import TodoView

handleEvent
  :: SqliteEnv
  -> TodoWenv
  -> TodoNode
  -> TodoModel
  -> TodoEvt
  -> [EventResponse TodoModel TodoEvt TodoModel TodoEvt]
handleEvent env wenv _ model evt =
  case evt of
    TodoInit -> [Producer (loadTodosProducer env), SetFocusOnKey "todoNew"]
    TodoNew ->
      [ Event TodoShowEdit
      , Model $ model & action .~ TodoAdding & activeTodo .~ def
      , SetFocusOnKey "todoDesc"
      ]
    TodoEdit idx td ->
      [ Event TodoShowEdit
      , Model $ model & action .~ TodoEditing idx & activeTodo .~ td
      , SetFocusOnKey "todoDesc"
      ]
    TodoAdd ->
      [Producer (addTodoProducer env wenv model), Event TodoHideEdit]
    TodoSave idx ->
      [Producer (updateTodoProducer env idx model), Event TodoHideEdit]
    TodoCancel -> [Event TodoHideEdit]
    TodoDeleteBegin idx todo ->
      [Model (model & action .~ TodoConfirmingDelete idx todo), SetFocusOnKey "cancelDelete"]
    TodoConfirmDelete idx todo ->
      [Model (model & action .~ TodoNone), Message (WidgetKey (todoRowKey todo)) AnimationStart]
    TodoCancelDelete -> case model ^. action of
      TodoConfirmingDelete _ todo ->
        [Model (model & action .~ TodoNone), SetFocusOnKey (WidgetKey (todoDeleteKey todo))]
      _ -> []
    TodoDelete idx todo -> [Producer (deleteTodoProducer env todo), SetFocusOnKey "todoNew"]
    TodosLoaded loadedTodos -> [Model $ model & todos .~ loadedTodos]
    TodoHideEditDone ->
      [ Model $ model & action .~ TodoNone & activeTodo .~ def
      , SetFocusOnKey (WidgetKey returnFocus)
      ]
      where
        returnFocus = case model ^. action of
          TodoEditing _ -> todoEditKey (model ^. activeTodo)
          _ -> "todoNew"
    TodoShowEdit -> [Message "animEditIn" AnimationStart, Message "animEditOut" AnimationStop]
    TodoHideEdit -> [Message "animEditIn" AnimationStop, Message "animEditOut" AnimationStart]

loadTodosProducer :: SqliteEnv -> (TodoEvt -> IO ()) -> IO ()
loadTodosProducer env sendMsg = do
  todos <- runAppM env loadAllTodos
  sendMsg (TodosLoaded todos)

addTodoProducer :: SqliteEnv -> WidgetEnv s e -> TodoModel -> (TodoEvt -> IO ()) -> IO ()
addTodoProducer env wenv model sendMsg = do
  let newTodo = model ^. activeTodo & todoId .~ currentTimeMs wenv
  _ <- runAppM env (saveTodo newTodo)
  todos <- runAppM env loadAllTodos
  sendMsg (TodosLoaded todos)

updateTodoProducer :: SqliteEnv -> Int -> TodoModel -> (TodoEvt -> IO ()) -> IO ()
updateTodoProducer env idx model sendMsg = do
  let updatedTodo = model ^. activeTodo
  runAppM env (updateExistingTodo (fromIntegral $ updatedTodo ^. todoId) updatedTodo)
  todos <- runAppM env loadAllTodos
  sendMsg (TodosLoaded todos)

deleteTodoProducer :: SqliteEnv -> Todo -> (TodoEvt -> IO ()) -> IO ()
deleteTodoProducer env todo sendMsg = do
  runAppM env (removeExistingTodo (fromIntegral $ todo ^. todoId))
  todos <- runAppM env loadAllTodos
  sendMsg (TodosLoaded todos)

initialTodos :: [Todo]
initialTodos = todos
  where
    items =
      [ Todo 1 Home Done "Tidy up the room"
      , Todo 2 Home Pending "Buy groceries"
      , Todo 3 Home Pending "Pay the bills"
      , Todo 4 Home Pending "Repair kitchen sink"
      , Todo 5 Work Done "Check the status of project A"
      , Todo 6 Work Pending "Finish project B"
      , Todo 7 Work Pending "Send email to clients"
      , Todo 8 Work Pending "Contact cloud services provider"
      ]
    todos = items

main :: IO ()
main = do
  hSetBuffering stdout NoBuffering
  dbPath <- resolveDatabasePath
  assetsDir <- resolveAssetsDir

  withSqliteEnv dbPath $ \env -> do
    runAppM env initializeDb

    existingTodos <- runAppM env loadAllTodos
    when (null existingTodos) $ do
      mapM_ (runAppM env . saveTodo) initialTodos

    startApp
      (TodoModel [] def TodoNone)
      (handleEvent env)
      buildUI
      (config assetsDir)
  where
    config assetsDir =
      [ appWindowTitle "Todo list"
      , appWindowIcon (pathText $ assetsDir </> "images" </> "icon.png")
      , appWindowState (MainWindowNormal (960, 760))
      , appTheme todoTheme
      , appFontDef "Regular" (pathText $ assetsDir </> "fonts" </> "Inter-Regular.ttf")
      , appFontDef "Medium" (pathText $ assetsDir </> "fonts" </> "Inter-Medium.ttf")
      , appFontDef "Bold" (pathText $ assetsDir </> "fonts" </> "Inter-Bold.ttf")
      , appInitEvent TodoInit
      ]

pathText :: FilePath -> Text
pathText = T.pack

resolveDatabasePath :: IO FilePath
resolveDatabasePath = do
  dataDir <- getAppUserDataDirectory "MonomerTodo"
  createDirectoryIfMissing True dataDir
  return (dataDir </> "todos.db")

resolveAssetsDir :: IO FilePath
resolveAssetsDir = do
  cwd <- getCurrentDirectory
  exeDir <- takeDirectory <$> getExecutablePath
  let candidates =
        [ cwd </> "assets"
        , exeDir </> "assets"
        , exeDir </> ".." </> "assets"
        ]
  existing <- filterM doesDirectoryExist candidates
  return . fromMaybe (cwd </> "assets") . listToMaybe $ existing
