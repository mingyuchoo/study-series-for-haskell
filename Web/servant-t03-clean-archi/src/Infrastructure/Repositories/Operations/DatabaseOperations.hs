module Infrastructure.Repositories.Operations.DatabaseOperations
  (
    initializeDatabase
  ) where


import Infrastructure.Repositories.SQLiteTodoRepository (migrate)


initializeDatabase :: IO ()
initializeDatabase = migrate
