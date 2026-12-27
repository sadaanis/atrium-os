pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property string mode: "standard"      // "standard" | "scientific" | "converter"
    property string angleUnit: "DEG"      // "DEG" | "RAD"
    property string expression: ""
    property string displayValue: "0"
    property string livePreview: ""
    property real memoryValue: 0
    property bool hasMemory: false
    property bool justEvaluated: false

    property var history: []

    // Unit Converter state
    property string convCategory: "Length"
    property int convFromIdx: 0
    property int convToIdx: 1
    property string convInput: "1"

    readonly property var converterUnits: ({
        "Length": [
            { name: "Meters (m)", factor: 1.0 },
            { name: "Kilometers (km)", factor: 1000.0 },
            { name: "Centimeters (cm)", factor: 0.01 },
            { name: "Millimeters (mm)", factor: 0.001 },
            { name: "Miles (mi)", factor: 1609.344 },
            { name: "Feet (ft)", factor: 0.3048 },
            { name: "Inches (in)", factor: 0.0254 }
        ],
        "Weight": [
            { name: "Kilograms (kg)", factor: 1.0 },
            { name: "Grams (g)", factor: 0.001 },
            { name: "Milligrams (mg)", factor: 0.000001 },
            { name: "Pounds (lb)", factor: 0.45359237 },
            { name: "Ounces (oz)", factor: 0.02834952 }
        ],
        "Temperature": [
            { name: "Celsius (°C)", id: "C" },
            { name: "Fahrenheit (°F)", id: "F" },
            { name: "Kelvin (K)", id: "K" }
        ],
        "Data": [
            { name: "Megabytes (MB)", factor: 1.0 },
            { name: "Gigabytes (GB)", factor: 1024.0 },
            { name: "Terabytes (TB)", factor: 1048576.0 },
            { name: "Kilobytes (KB)", factor: 1 / 1024.0 },
            { name: "Bytes (B)", factor: 1 / 1048576.0 }
        ],
        "Speed": [
            { name: "km/h", factor: 1.0 },
            { name: "m/s", factor: 3.6 },
            { name: "mph", factor: 1.609344 },
            { name: "Knots (kn)", factor: 1.852 }
        ],
        "Time": [
            { name: "Seconds (s)", factor: 1.0 },
            { name: "Minutes (min)", factor: 60.0 },
            { name: "Hours (hr)", factor: 3600.0 },
            { name: "Days (d)", factor: 86400.0 },
            { name: "Milliseconds (ms)", factor: 0.001 }
        ]
    })

    readonly property string convOutput: {
        const val = parseFloat(root.convInput)
        if (isNaN(val))
            return "0"
        const list = root.converterUnits[root.convCategory] || []
        if (list.length === 0)
            return "0"
        const fromU = list[Math.min(root.convFromIdx, list.length - 1)]
        const toU = list[Math.min(root.convToIdx, list.length - 1)]
        if (root.convCategory === "Temperature") {
            let c = val
            if (fromU.id === "F") c = (val - 32) * 5 / 9
            else if (fromU.id === "K") c = val - 273.15
            let res = c
            if (toU.id === "F") res = (c * 9 / 5) + 32
            else if (toU.id === "K") res = c + 273.15
            return root.formatNumber(res)
        }
        const base = val * fromU.factor
        const out = base / toU.factor
        return root.formatNumber(out)
    }

    function factorial(n: real): real {
        if (n < 0 || !Number.isInteger(n))
            return NaN
        if (n > 170)
            return Infinity
        let r = 1
        for (let i = 2; i <= n; i++)
            r *= i
        return r
    }

    function formatNumber(val: real): string {
        if (typeof val !== "number" || isNaN(val))
            return "Error"
        if (!isFinite(val))
            return val > 0 ? "∞" : "-∞"
        if (Math.abs(val) < 1e-12)
            return "0"
        if (Math.abs(val) >= 1e12 || (Math.abs(val) > 0 && Math.abs(val) < 1e-6))
            return val.toExponential(6).replace(/\.?0+e/, "e")
        const rounded = Math.round(val * 1e10) / 1e10
        return String(rounded)
    }

    function evaluateFormula(raw: string): string {
        if (!raw || raw.trim() === "")
            return ""
        try {
            let s = raw.trim()
            s = s.replace(/×/g, "*").replace(/÷/g, "/").replace(/−/g, "-")
            s = s.replace(/π/g, "(Math.PI)").replace(/\be\b/g, "(Math.E)")
            // Replace factorials e.g. 5! or (3+2)!
            s = s.replace(/(\d+|\([^()]+\))!/g, "root.factorial($1)")
            // Replace percentage e.g. 50% -> (50/100)
            s = s.replace(/(\d+(?:\.\d+)?)%/g, "($1/100)")
            // Square root
            s = s.replace(/√\(/g, "Math.sqrt(")
            s = s.replace(/√(\d+(?:\.\d+)?)/g, "Math.sqrt($1)")
            // Trig functions respecting DEG/RAD
            const toRad = root.angleUnit === "DEG" ? "(Math.PI/180)*" : ""
            const fromRad = root.angleUnit === "DEG" ? "(180/Math.PI)*" : ""
            s = s.replace(/\basin\(/g, `(${fromRad}Math.asin(`)
            s = s.replace(/\bacos\(/g, `(${fromRad}Math.acos(`)
            s = s.replace(/\batan\(/g, `(${fromRad}Math.atan(`)
            s = s.replace(/\bsin\(/g, `Math.sin(${toRad}`)
            s = s.replace(/\bcos\(/g, `Math.cos(${toRad}`)
            s = s.replace(/\btan\(/g, `Math.tan(${toRad}`)
            s = s.replace(/\blog\(/g, "Math.log10(")
            s = s.replace(/\bln\(/g, "Math.log(")
            s = s.replace(/\babs\(/g, "Math.abs(")
            s = s.replace(/\^/g, "**")

            // Auto-close open parentheses
            let openParens = 0
            for (let i = 0; i < s.length; i++) {
                if (s[i] === "(") openParens++
                else if (s[i] === ")") openParens = Math.max(0, openParens - 1)
            }
            while (openParens > 0) {
                s += ")"
                openParens--
            }

            const fn = new Function("root", `return (${s});`)
            const val = fn(root)
            return root.formatNumber(val)
        } catch (e) {
            return ""
        }
    }

    function updatePreview(): void {
        if (root.expression === "") {
            root.livePreview = ""
            root.displayValue = "0"
            return
        }
        const preview = root.evaluateFormula(root.expression)
        root.livePreview = preview
        root.displayValue = root.expression
    }

    function inputToken(token: string): void {
        const ops = ["+", "−", "×", "÷", "^"]
        if (root.justEvaluated) {
            if (ops.includes(token) || token === "%" || token === "!") {
                root.expression = root.displayValue + token
            } else {
                root.expression = token
            }
            root.justEvaluated = false
        } else {
            root.expression += token
        }
        root.updatePreview()
    }

    function inputFunction(fnName: string): void {
        if (root.justEvaluated) {
            root.expression = `${fnName}(${root.displayValue})`
            root.justEvaluated = false
        } else {
            root.expression += `${fnName}(`
        }
        root.updatePreview()
    }

    function clearAll(): void {
        root.expression = ""
        root.displayValue = "0"
        root.livePreview = ""
        root.justEvaluated = false
    }

    function backspace(): void {
        if (root.justEvaluated) {
            root.clearAll()
            return
        }
        if (root.expression.length > 0) {
            root.expression = root.expression.slice(0, -1)
            root.updatePreview()
        }
    }

    function toggleSign(): void {
        if (root.expression === "")
            return
        if (root.expression.startsWith("-(") && root.expression.endsWith(")")) {
            root.expression = root.expression.slice(2, -1)
        } else if (root.expression.startsWith("-")) {
            root.expression = root.expression.slice(1)
        } else {
            root.expression = `-(${root.expression})`
        }
        root.updatePreview()
    }

    function evaluate(): void {
        if (root.expression.trim() === "")
            return
        const res = root.evaluateFormula(root.expression)
        if (res === "" || res === "Error") {
            root.displayValue = "Error"
            root.livePreview = ""
            root.justEvaluated = true
            return
        }
        const now = new Date()
        const stamp = `${String(now.getHours()).padStart(2, "0")}:${String(now.getMinutes()).padStart(2, "0")}`
        const nextHist = [{
            expression: root.expression,
            result: res,
            time: stamp
        }].concat(root.history.slice(0, 49))
        root.history = nextHist
        root.displayValue = res
        root.expression = res
        root.livePreview = ""
        root.justEvaluated = true
    }

    function clearHistory(): void {
        root.history = []
    }

    function memoryClear(): void {
        root.memoryValue = 0
        root.hasMemory = false
    }

    function memoryRecall(): void {
        if (!root.hasMemory)
            return
        root.inputToken(String(root.memoryValue))
    }

    function memoryAdd(sign: int): void {
        const current = parseFloat(root.livePreview !== "" ? root.livePreview : root.displayValue)
        if (!isNaN(current)) {
            root.memoryValue += sign * current
            root.hasMemory = true
        }
    }

    function copyResult(): void {
        const textToCopy = root.mode === "converter"
            ? root.convOutput
            : (root.livePreview !== "" && !root.justEvaluated ? root.livePreview : root.displayValue)
        Quickshell.clipboardText = textToCopy
    }

    function handleKeyEvent(event: var, escapeClears: bool): bool {
        if (root.mode === "converter")
            return false
        if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
            return false

        const k = event.text || ""
        if (k >= "0" && k <= "9") {
            root.inputToken(k)
            return true
        }
        if (event.key >= Qt.Key_0 && event.key <= Qt.Key_9) {
            root.inputToken(String(event.key - Qt.Key_0))
            return true
        }
        if (k === "." || k === "," || event.key === Qt.Key_Period || event.key === Qt.Key_Comma) {
            root.inputToken(".")
            return true
        }
        if (k === "(" || k === ")" || k === "%" || k === "^" || k === "!") {
            root.inputToken(k)
            return true
        }
        if (k === "+" || event.key === Qt.Key_Plus) {
            root.inputToken("+")
            return true
        }
        if (k === "-" || k === "−" || event.key === Qt.Key_Minus) {
            root.inputToken("−")
            return true
        }
        if (k === "*" || k === "×" || event.key === Qt.Key_Asterisk) {
            root.inputToken("×")
            return true
        }
        if (k === "/" || k === "÷" || event.key === Qt.Key_Slash) {
            root.inputToken("÷")
            return true
        }
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || k === "=" || event.key === Qt.Key_Equal) {
            root.evaluate()
            return true
        }
        if (event.key === Qt.Key_Backspace) {
            root.backspace()
            return true
        }
        if (event.key === Qt.Key_Delete || k === "c" || k === "C" || (escapeClears && event.key === Qt.Key_Escape)) {
            root.clearAll()
            return true
        }
        return false
    }
}
