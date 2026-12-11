import Adapters.Sqlite.AccountsSpec qualified
import Adapters.Sqlite.MarketSpec qualified

import Test.Hspec

main :: IO ()
main = hspec $ do
  Adapters.Sqlite.MarketSpec.spec
  Adapters.Sqlite.AccountsSpec.spec
