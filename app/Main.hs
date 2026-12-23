module Main where

import qualified Data.Text.IO as T
import Flow.Parser (parseFlow)
import Flow.Validate (renderIssue, validate)
import Outline (outline)
import System.Environment (getArgs)
import System.Exit (die)

main :: IO ()
main = do
    args <- getArgs
    case args of
        ["outline", "-"] -> interact outline
        ["outline", path] -> readFile path >>= putStr . outline
        ["check", path] -> do
            input <- if path == "-" then T.getContents else T.readFile path
            case parseFlow path input of
                Left err -> die err
                Right tree -> case validate tree of
                    [] -> putStrLn "Workflow OK"
                    issues -> die (unlines (map (renderIssue path input) issues))
        _ -> die "Usage: oflow (outline|check) FILE|-"
