{-# LANGUAGE OverloadedStrings #-}

module Todo.Web.SecuritySpec
  ( spec
  ) where

import Data.Text qualified as Text
import Test.Hspec
import Todo.Web.Security

spec :: Spec
spec = do
  describe "Sec-Fetch-Site 확인" $ do
    it "같은 출처의 요청만 받아들인다" $
      checkFetchSite (Just "same-origin") `shouldBe` Right ()

    it "다른 사이트의 요청을 거부한다" $
      checkFetchSite (Just "cross-site") `shouldBe` Left (FetchSiteForeign "cross-site")

    it "같은 사이트라도 같은 출처가 아니면 거부한다" $
      checkFetchSite (Just "same-site") `shouldBe` Left (FetchSiteForeign "same-site")

    it "사용자가 직접 연 요청도 변경에는 쓰지 않는다" $
      checkFetchSite (Just "none") `shouldBe` Left (FetchSiteForeign "none")

    it "헤더가 없으면 거부한다" $
      checkFetchSite Nothing `shouldBe` Left FetchSiteMissing

    it "값을 대소문자까지 그대로 비교한다" $
      checkFetchSite (Just "Same-Origin") `shouldBe` Left (FetchSiteForeign "Same-Origin")

  describe "거부 안내" $ do
    it "받은 헤더 값을 화면에 되돌려 주지 않는다" $
      renderFetchSiteRejection (FetchSiteForeign "<script>evil</script>")
        `shouldNotSatisfy` Text.isInfixOf "script"

    it "헤더가 없을 때와 다른 출처일 때의 안내가 다르다" $
      renderFetchSiteRejection FetchSiteMissing
        `shouldNotBe` renderFetchSiteRejection (FetchSiteForeign "cross-site")
