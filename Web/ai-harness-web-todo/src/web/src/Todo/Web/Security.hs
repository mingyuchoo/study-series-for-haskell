{-# LANGUAGE DerivingStrategies #-}
{-# LANGUAGE OverloadedStrings  #-}

module Todo.Web.Security
  ( FetchSiteRejection (..)
  , checkFetchSite
  , renderFetchSiteRejection
  ) where

import Data.Text (Text)

data FetchSiteRejection = FetchSiteMissing
                        | FetchSiteForeign Text
  deriving stock (Eq, Show)

checkFetchSite :: Maybe Text -> Either FetchSiteRejection ()
checkFetchSite header = case header of
  Nothing            -> Left FetchSiteMissing
  Just "same-origin" -> Right ()
  Just other         -> Left (FetchSiteForeign other)

renderFetchSiteRejection :: FetchSiteRejection -> Text
renderFetchSiteRejection rejection = case rejection of
  FetchSiteMissing ->
    "이 브라우저에서는 변경 요청을 확인할 수 없어 처리하지 않았습니다."
  FetchSiteForeign _ ->
    "다른 사이트에서 온 변경 요청이므로 처리하지 않았습니다."
