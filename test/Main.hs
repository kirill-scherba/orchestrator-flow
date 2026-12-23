module Main where

import Control.Monad (unless)
import Outline (outline)
import System.Exit (die)
import Test.QuickCheck

assertEqual :: String -> String -> String -> IO ()
assertEqual name expected actual =
    unless (actual == expected) (die (name ++ ": got " ++ show actual))

main :: IO ()
main = do
    assertEqual "empty" "" (outline "# Notes\n\n")
    assertEqual "metadata" "" (outline "defaults:\n    retry 0\nconst A = \"x:\"\n")
    assertEqual "CRLF" "Ready:\n    a: x -> Done\n"
        (outline "Ready:\r\n    # Hidden:\r\n    a: x -> Done\r\n        prompt $A\r\n")
    let rule = "Ready:\n    developer: plan/approved -> InProgress\n"
    result <- quickCheckResult $ \(PrintableString value) ->
        outline (rule ++ "        prompt " ++ show value ++ "\n") == rule
    unless (isSuccess result) (die "A field changed the outline")
