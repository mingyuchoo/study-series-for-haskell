module Main
    ( main
    ) where

import           Luck.Api                 (api)
import           Luck.App                 (AppEnv (..), runAppM)
import           Luck.Auth                (jwtSettingsFromSecret)
import           Luck.Config              (Config (..), loadConfig)
import           Luck.DB                  (initSchema, newConnPool)
import           Luck.Email               (newEmailSender)
import           Luck.Repository.User     (promoteAdmins)
import           Luck.Server              (server)
import           Luck.Web.Middleware
    ( corsMiddleware
    , newRateLimiter
    , rateLimit
    , securityHeaders
    )
import           Network.HTTP.Types       (status200)
import           Network.Wai
    ( pathInfo
    , responseFile
    )
import           Network.Wai.Application.Static
    ( defaultFileServerSettings
    , staticApp
    )
import           Network.Wai.Handler.Warp (run)
import           Servant
import           System.Environment       (lookupEnv)
import           System.FilePath          ((</>))
import           System.IO
    ( BufferMode (LineBuffering)
    , hSetBuffering
    , stderr
    , stdout
    )
import           WaiAppStatic.Types
    ( ss404Handler
    , ssIndices
    , unsafeToPiece
    )
import           Servant.Auth.Server
    ( CookieSettings
    , JWTSettings
    , defaultCookieSettings
    )

type Ctx = '[CookieSettings, JWTSettings]

mkApi :: AppEnv -> Application
mkApi env =
  serveWithContext api ctx $
    hoistServerWithContext api (Proxy @Ctx) (runAppM env) server
  where
    ctx :: Context Ctx
    ctx = defaultCookieSettings :. envJwt env :. EmptyContext

spaApp :: FilePath -> Application
spaApp dir = staticApp settings
  where
    settings =
      (defaultFileServerSettings dir)
        { ssIndices = [unsafeToPiece "index.html"]
        , ss404Handler = Just indexFallback
        }
    indexFallback _req send =
      send $
        responseFile
          status200
          [("Content-Type", "text/html; charset=utf-8")]
          (dir </> "index.html")
          Nothing

mkApp :: AppEnv -> FilePath -> Application
mkApp env staticDir req send =
  case pathInfo req of
    ("api" : _) -> mkApi env req send
    _           -> spaApp staticDir req send

main :: IO ()
main = do
  hSetBuffering stdout LineBuffering
  hSetBuffering stderr LineBuffering
  cfg <- loadConfig
  staticDir <- maybe "static" id <$> lookupEnv "STATIC_DIR"
  pool <- newConnPool (cfgDbUrl cfg)
  initSchema pool
  promoteAdmins pool (cfgAdminEmails cfg)
  emailSender <- newEmailSender (cfgAcsConnString cfg) (cfgAcsSender cfg)
  limiter <- newRateLimiter
  let jwtCfg = jwtSettingsFromSecret (cfgJwtSecret cfg)
      env = AppEnv pool jwtCfg cfg emailSender
      middleware =
        rateLimit limiter
          . securityHeaders (cfgIsProduction cfg)
          . corsMiddleware (cfgAllowedOrigins cfg)
  putStrLn ("Luck backend listening on :" <> show (cfgPort cfg))
  run (cfgPort cfg) (middleware (mkApp env staticDir))
