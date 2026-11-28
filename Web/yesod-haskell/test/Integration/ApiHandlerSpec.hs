{-# LANGUAGE OverloadedStrings #-}

module Integration.ApiHandlerSpec
  ( spec
  ) where

import Foundation
import Model
import TestFoundation (makeTestFoundation)

import Test.Hspec
import Yesod.Test

import Control.Monad.IO.Class (liftIO)
import Data.Aeson (object, (.=))
import Data.Aeson qualified as Aeson
import Data.Time (getCurrentTime)
import Database.Persist hiding (get)
import Database.Persist.Sql (SqlPersistT, runSqlPool, toSqlKey)

runDB :: SqlPersistT IO a -> YesodExample App a
runDB action = do
  app <- getTestYesod
  liftIO $ runSqlPool action (appConnectionPool app)

spec :: Spec
spec = yesodSpecWithSiteGenerator makeTestFoundation $ do
  ydescribe "GET /api/posts" $ do
    yit "빈 목록을 반환한다" $ do
      get ApiPostListR
      statusIs 200
      bodyContains "\"posts\":[]"

    yit "포스트가 있으면 목록에 포함된다" $ do
      now <- liftIO getCurrentTime
      uid <- runDB $ insert $ User "유저" "u@test.com" "hash" now
      _ <- runDB $ insert $ Post "테스트 포스트" "본문 내용" uid now now
      get ApiPostListR
      statusIs 200
      bodyContains "테스트 포스트"

  ydescribe "GET /api/posts/:id" $ do
    yit "존재하는 포스트를 조회한다" $ do
      now <- liftIO getCurrentTime
      uid <- runDB $ insert $ User "유저" "u@test.com" "hash" now
      pid <- runDB $ insert $ Post "상세조회" "본문" uid now now
      get (ApiPostDetailR pid)
      statusIs 200
      bodyContains "상세조회"

    yit "존재하지 않는 포스트는 404를 반환한다" $ do
      get (ApiPostDetailR (toSqlKey 99999))
      statusIs 404

  ydescribe "POST /api/posts" $ do
    yit "미인증 시 리다이렉트한다" $ do
      request $ do
        setMethod "POST"
        setUrl ApiPostListR
        addRequestHeader ("Content-Type", "application/json")
        setRequestBody
          $ Aeson.encode
          $ object
            [ "title" .= ("제목" :: String)
            , "content" .= ("본문" :: String)
            ]
      statusIs 303

  ydescribe "GET /api/posts/:postId/comments" $ do
    yit "빈 댓글 목록을 반환한다" $ do
      now <- liftIO getCurrentTime
      uid <- runDB $ insert $ User "유저" "u@test.com" "hash" now
      pid <- runDB $ insert $ Post "포스트" "본문" uid now now
      get (ApiCommentListR pid)
      statusIs 200
      bodyContains "\"comments\":[]"

    yit "댓글이 있으면 목록에 포함된다" $ do
      now <- liftIO getCurrentTime
      uid <- runDB $ insert $ User "유저" "u@test.com" "hash" now
      pid <- runDB $ insert $ Post "포스트" "본문" uid now now
      _ <- runDB $ insert $ Comment "테스트 댓글" pid uid now
      get (ApiCommentListR pid)
      statusIs 200
      bodyContains "테스트 댓글"

  ydescribe "GET / (홈)" $ do
    yit "홈 페이지가 200을 반환한다" $ do
      get HomeR
      statusIs 200

  ydescribe "GET /posts (포스트 목록)" $ do
    yit "포스트 목록 페이지가 200을 반환한다" $ do
      get PostListR
      statusIs 200

  ydescribe "GET /auth/register (회원가입)" $ do
    yit "회원가입 페이지가 200을 반환한다" $ do
      get RegisterR
      statusIs 200

  ydescribe "GET /auth/login (로그인)" $ do
    yit "로그인 페이지가 200을 반환한다" $ do
      get LoginR
      statusIs 200
