{-# LANGUAGE DataKinds         #-}
{-# LANGUAGE DeriveGeneric     #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE TypeOperators     #-}

module Lib
  ( appRunner
  ) where


import Control.Exception (try)
import Control.Monad.IO.Class (liftIO)

import Data.Aeson (FromJSON, ToJSON)
import Data.Text (Text, pack)

import Database.SQLite.Simple
  ( Connection
  , FromRow (..)
  , Only (Only)
  , ToRow (..)
  , close
  , execute
  , execute_
  , field
  , lastInsertRowId
  , open
  , query
  , query_
  )

import GHC.Generics (Generic)

import Lucid

import Network.Wai (Application)
import Network.Wai.Application.Static (defaultWebAppSettings)
import Network.Wai.Handler.Warp (run)

import Servant
  ( Capture
  , Delete
  , Get
  , Handler
  , JSON
  , Post
  , Proxy (..)
  , Put
  , Raw
  , ReqBody
  , Server
  , serve
  , serveDirectoryWith
  , type (:<|>) (..)
  , type (:>)
  )
import Servant.HTML.Lucid (HTML)


data User = User
  { userId   :: Int
  , userName :: String
  }
  deriving (Eq, Generic, Show)

newtype NewUser = NewUser { newUserName :: String }
  deriving (Eq, Generic, Show)

instance FromJSON NewUser

instance ToJSON NewUser

newtype ValidationError = ValidationError { errorMessage :: Text }
  deriving (Eq, Generic, Show)

instance ToJSON ValidationError

instance FromJSON User

instance ToJSON User

instance FromRow User where
  fromRow = User <$> field <*> field

instance ToRow User where
  toRow (User userId userName) = toRow (userId, userName)


baseTemplate :: Text -> Html () -> Html () -> Html ()
baseTemplate title headContent bodyContent = doctypehtml_ $ do
  head_ $ do
    meta_ [charset_ "utf-8"]
    meta_ [name_ "viewport", content_ "width=device-width, initial-scale=1.0"]
    title_ (toHtml title)
    link_ [rel_ "stylesheet", href_ "/static/css/style.css"]
    headContent
  body_ $ do
    div_ [class_ "container"] $ do
      h1_ (toHtml title)
      bodyContent
    script_ [src_ "/static/js/main.js"] ("" :: Text)

indexTemplate :: [User] -> Html ()
indexTemplate users = baseTemplate "User Management" mempty $ do
  div_ [id_ "message-container"] mempty

  div_ [class_ "container"] $ do
    h2_ [id_ "form-title"] "Create New User"
    form_ [id_ "user-form"] $ do
      input_ [type_ "hidden", id_ "form-mode", name_ "form-mode", value_ "create"]
      input_ [type_ "hidden", id_ "userId", name_ "userId"]
      div_ [class_ "form-group"] $ do
        label_ [for_ "userName"] "User Name:"
        input_ [type_ "text", id_ "userName", name_ "userName", required_ "required"]
      button_ [type_ "submit", class_ "btn btn-success", id_ "submit-btn"] "Create User"
      button_ [type_ "button", class_ "btn", onclick_ "resetForm()"] "Reset"

  div_ [class_ "container"] $ do
    h2_ "User List"
    table_ $ do
      thead_ $ do
        tr_ $ do
          th_ "ID"
          th_ "Name"
          th_ "Actions"
      tbody_ [id_ "users-table-body"] $ do
        if null users
          then tr_ $ td_ [colspan_ "3"] "No users found"
          else mapM_ userRow users

userRow :: User -> Html ()
userRow user = tr_ $ do
  td_ (toHtml $ show $ userId user)
  td_ (toHtml $ userName user)
  td_ $ do
    button_
      [ class_ "btn"
      , onclick_ $
          "editUser(" <> pack (show $ userId user) <> ", '" <> pack (userName user) <> "')"
      ]
      "Edit"
    button_
      [class_ "btn btn-danger", onclick_ $ "deleteUser(" <> pack (show $ userId user) <> ")"]
      "Delete"


appRunner :: IO ()
appRunner = do
  migrate
  putStrLn "Server is started at port: 4000"
  run 4000 app

app :: Application
app = serve appAPI appServer


type UserAPI =
  "users" :> Get '[JSON] [User]
    :<|> "users" :> ReqBody '[JSON] NewUser :> Post '[JSON] (Either ValidationError [User])
    :<|> "users" :> Capture "userId" Int :> Get '[JSON] [User]
    :<|> "users"
      :> Capture "userId" Int
      :> ReqBody '[JSON] User
      :> Put '[JSON] (Either ValidationError [User])
    :<|> "users" :> Capture "userId" Int :> Delete '[JSON] [User]

type WebAPI =
  Get '[HTML] (Html ())
    :<|> "static" :> Raw

type AppAPI = WebAPI :<|> UserAPI

appAPI :: Proxy AppAPI
appAPI = Proxy

appServer :: Server AppAPI
appServer = webServer :<|> userServer

webServer :: Server WebAPI
webServer = indexHandler :<|> serveDirectoryWith (defaultWebAppSettings "static")
  where
    indexHandler :: Handler (Html ())
    indexHandler = do
      users <- liftIO selectAllUser
      return $ indexTemplate users

userServer :: Server UserAPI
userServer =
  getAll
    :<|> postOne
    :<|> getOne
    :<|> putOne
    :<|> delOne
  where
    getAll :: Handler [User]
    getAll = liftIO selectAllUser

    postOne :: NewUser -> Handler (Either ValidationError [User])
    postOne newUser = liftIO $ validateAndInsertUser newUser

    getOne :: Int -> Handler [User]
    getOne = liftIO . selectOneUser

    putOne :: Int -> User -> Handler (Either ValidationError [User])
    putOne uId user = liftIO $ validateAndUpdateUser uId user

    delOne :: Int -> Handler [User]
    delOne uId = liftIO $ deleteOneUser uId


withConn :: (Connection -> IO a) -> IO a
withConn action = do
  conn <- open "test.db"
  a <- action conn
  close conn
  pure a

migrate :: IO ()
migrate = withConn $ \conn ->
  execute_
    conn
    "CREATE TABLE IF NOT EXISTS haskell_user (userId INTEGER PRIMARY KEY AUTOINCREMENT, userName TEXT)"

insertOneUser :: NewUser -> IO [User]
insertOneUser newUser = withConn $ \conn -> do
  execute conn "INSERT INTO haskell_user (userName) VALUES (?)" (Only (newUserName newUser))
  rowId <- lastInsertRowId conn
  query conn "SELECT userId, userName FROM haskell_user WHERE userId = ?" (Only rowId)

selectOneUser :: Int -> IO [User]
selectOneUser uId = withConn $ \conn ->
  query conn "SELECT userId, userName FROM haskell_user WHERE userId = (?)" (Only uId)

selectAllUser :: IO [User]
selectAllUser = withConn $ \conn ->
  query_ conn "SELECT userId, userName FROM haskell_user"

updateOneUser :: Int -> User -> IO [User]
updateOneUser uId user@(User _ uName) = withConn $ \conn -> do
  _ <- execute conn "UPDATE haskell_user SET userName = (?) WHERE userId = (?)" (uName, uId)
  query
    conn
    "SELECT userId, userName FROM haskell_user WHERE userId = (?) AND userName = (?)"
    user

deleteOneUser :: Int -> IO [User]
deleteOneUser uId = withConn $ \conn -> do
  user <-
    query conn "SELECT userId, userName FROM haskell_user WHERE userId = (?)" (Only uId)
  execute conn "DELETE FROM haskell_user WHERE userId = (?)" (Only uId)
  return user

validateUsername :: String -> Either ValidationError ()
validateUsername name
  | null name = Left $ ValidationError "Username cannot be empty"
  | length name < 3 = Left $ ValidationError "Username must be at least 3 characters long"
  | length name > 50 = Left $ ValidationError "Username must be at most 50 characters long"
  | not
      (all (\c -> c `elem` ['a' .. 'z'] ++ ['A' .. 'Z'] ++ ['0' .. '9'] ++ [' ', '_', '-']) name) =
      Left $
        ValidationError
          "Username can only contain letters, numbers, spaces, underscores, and hyphens"
  | otherwise = Right ()

validateAndInsertUser :: NewUser -> IO (Either ValidationError [User])
validateAndInsertUser newUser = do
  case validateUsername (newUserName newUser) of
    Left err -> return $ Left err
    Right () -> do
      result <- try (insertOneUser newUser) :: IO (Either IOError [User])
      case result of
        Left e -> return $ Left $ ValidationError $ pack $ "Database error: " ++ show e
        Right users -> return $ Right users

validateAndUpdateUser :: Int -> User -> IO (Either ValidationError [User])
validateAndUpdateUser uId user = do
  case validateUsername (userName user) of
    Left err -> return $ Left err
    Right () -> do
      result <- try (updateOneUser uId user) :: IO (Either IOError [User])
      case result of
        Left e -> return $ Left $ ValidationError $ pack $ "Database error: " ++ show e
        Right users -> return $ Right users
