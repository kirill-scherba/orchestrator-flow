module Main where

import Outline (outline)
import System.Environment (getArgs)
import System.Exit (die)

main :: IO ()
main = do
    args <- getArgs
    case args of
        ["outline", "-"] -> interact outline
        ["outline", path] -> readFile path >>= putStr . outline
        _ -> die "Usage: oflow outline FILE|-"
