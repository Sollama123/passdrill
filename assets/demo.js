(() => {
  "use strict";

  const $ = id => document.getElementById(id);
  const clamp = (n, min, max) => Math.min(max, Math.max(min, Math.trunc(n)));
  const encoder = new TextEncoder();
  const decode = bytes => String.fromCharCode(...bytes);
  const bytes = text => Array.from(encoder.encode(text));
  const plural = (n, word) => `${n} ${word}${n === 1 ? "" : "s"}`;

  // native/PasswordPolicy.swift — preset definitions.
  const LengthPreset = [
    ["Very weak", 6], ["Weak", 8], ["Fair", 10], ["Good", 12],
    ["Strong", 16], ["Very strong", 20], ["Super strong", 24],
    ["Maximum", 32], ["Extreme", 48], ["Ultra", 64], ["Custom", null]
  ];

  const SymbolPreset = [
    ["Standard", "!@#$%^&*()-_=+?"],
    ["Common website-compatible", "!@#$%*-_=+?"],
    ["Easy keyboard", "!@#$%&*?"],
    ["Simple", "!@#$"],
    ["All ASCII punctuation", "!\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~"],
    ["Custom", null]
  ];

  const TrainingDifficulty = [
    ["Quick", 2, 3],
    ["Normal", 3, 7],
    ["Focused", 5, 10],
    ["Intensive", 5, 20],
    ["Extreme", 10, 40],
    ["Custom", null, null]
  ];

  const HintStyle = [
    "Show first character",
    "Show last character",
    "Show first and last characters",
    "Show first character of each group",
    "Reveal for 2 seconds",
    "Reveal for 5 seconds"
  ];

  const StrengthLevel = [
    ["Very weak", "#FF6B6B"],
    ["Weak", "#FF9F43"],
    ["Fair", "#FFD166"],
    ["Good", "#A7E37C"],
    ["Strong", "#6FDC8C"],
    ["Very strong", "#3FD4C4"],
    ["Excellent", "#B48CFF"],
    ["Exceptional", "#D7A4FF"]
  ];

  function strengthIndex(bits) {
    return [28, 36, 50, 60, 80, 100, 130, Infinity]
      .findIndex(limit => bits < limit);
  }

  // native/PasswordPolicy.swift — editable policy and validation.
  class PasswordPolicy {
    constructor(values = {}) {
      Object.assign(this, {
        length: 16,
        lowercase: true,
        uppercase: true,
        digits: true,
        symbols: true,
        excludeAmbiguous: true,
        excludeSimilarSymbols: false,
        avoidRepeatedCharacters: false,
        avoidConsecutiveRepeats: false,
        easyTyping: false,
        numbersOnly: false,
        useCustomSymbols: false,
        symbolPreset: 0,
        customSymbols: "!@#$%^&*()-_=+[]{};:,.?/~",
        excludedCharacters: ""
      }, values);
    }

    get activeSymbolSource() {
      return this.symbolPreset === 5
        ? this.customSymbols
        : SymbolPreset[this.symbolPreset][1];
    }

    static isAlphanumeric(b) {
      return (b >= 48 && b <= 57) ||
        (b >= 65 && b <= 90) || (b >= 97 && b <= 122);
    }

    get customSymbolsMessage() {
      if (this.symbolPreset !== 5 ||
          !this.symbols || this.easyTyping || this.numbersOnly) return null;

      for (const b of bytes(this.customSymbols)) {
        if ([32, 9, 10, 13].includes(b))
          return "Custom special characters cannot contain spaces or line breaks.";
        if (PasswordPolicy.isAlphanumeric(b))
          return "Custom special characters cannot include letters or numbers.";
        if (b < 33 || b > 126)
          return "Custom special characters can only contain ASCII punctuation.";
      }
      return null;
    }

    filtered(value) {
      const seen = new Set();
      const excluded = new Set(bytes(this.excludedCharacters));
      const ambiguous = new Set(bytes("0Oo1lI|"));
      const similar = new Set(bytes("`'\";:,.|"));

      return bytes(value).filter(b => {
        if (b < 33 || b > 126) return false;
        if (this.excludeAmbiguous && ambiguous.has(b)) return false;
        if (this.excludeSimilarSymbols && similar.has(b)) return false;
        if (excluded.has(b) || seen.has(b)) return false;
        seen.add(b);
        return true;
      });
    }

    get characterGroups() {
      const groups = [];
      if (this.numbersOnly) return [this.filtered("0123456789")];
      if (this.lowercase) groups.push(this.filtered("abcdefghijklmnopqrstuvwxyz"));
      if (this.uppercase) groups.push(this.filtered("ABCDEFGHIJKLMNOPQRSTUVWXYZ"));
      if (this.digits) groups.push(this.filtered("0123456789"));
      if (this.symbols && !this.easyTyping) {
        groups.push(this.filtered(this.activeSymbolSource)
          .filter(b => !PasswordPolicy.isAlphanumeric(b)));
      }
      return groups;
    }

    get alphabet() {
      return [...new Set(this.characterGroups.flat())].sort((a, b) => a - b);
    }

    get validationMessage() {
      if (!Number.isInteger(this.length) || this.length < 6 || this.length > 64)
        return "Choose a length between 6 and 64.";

      const customError = this.customSymbolsMessage;
      if (customError) return customError;

      const groups = this.characterGroups;
      if (!groups.length) {
        if (this.easyTyping && this.symbols && !this.numbersOnly &&
            !this.lowercase && !this.uppercase && !this.digits)
          return "Easy to type excludes special characters. Enable letters or numbers.";
        return "Choose at least one character type.";
      }

      if (groups.some(group => !group.length)) {
        if (this.numbersOnly)
          return "Numbers are unavailable after exclusions. Review the excluded characters.";
        if (this.symbols && !this.easyTyping && this.symbolPreset === 5) {
          const customGroup = this.filtered(this.activeSymbolSource)
            .filter(b => !PasswordPolicy.isAlphanumeric(b));
          if (!customGroup.length)
            return "Custom special characters are empty or entirely excluded.";
        }
        return "An enabled character type has no characters left after exclusions.";
      }

      if (groups.length > this.length)
        return `Length must be at least ${groups.length} to include every selected character type.`;

      const unique = new Set(groups.flat()).size;
      if (this.avoidRepeatedCharacters && this.length > unique)
        return "Not enough unique characters for this length. Disable repeated-character avoidance or add character types.";
      if (this.avoidConsecutiveRepeats && unique < 2 && this.length > 1)
        return "Enable more characters to avoid repetition.";

      return null;
    }

    get isValid() {
      return this.validationMessage === null;
    }

    get entropyIsUpperBound() {
      return this.avoidRepeatedCharacters || this.avoidConsecutiveRepeats;
    }

    // native/PasswordPolicy.swift — entropyBits, inclusion–exclusion.
    get entropyBits() {
      const groups = this.characterGroups;
      if (!groups.length) return 0;

      const count = new Set(groups.flat()).size;
      if (this.entropyIsUpperBound)
        return this.length * Math.log2(Math.max(1, count));

      const total = groups.reduce((sum, group) => sum + group.length, 0);
      let possibilities = 0;

      for (let mask = 0; mask < (1 << groups.length); mask++) {
        let excluded = 0;
        let includedGroups = 0;
        for (let i = 0; i < groups.length; i++) {
          if (mask & (1 << i)) {
            excluded += groups[i].length;
            includedGroups++;
          }
        }
        const term = Math.pow(total - excluded, this.length);
        possibilities += includedGroups % 2 === 0 ? term : -term;
      }
      return possibilities > 0 ? Math.log2(possibilities) : 0;
    }
  }

  // native/PasswordPolicy.swift — CustomPassword.
  const CustomPassword = {
    maxLength: 128,
    validationMessage(text) {
      if (/^[\t\p{Zs}]*$/u.test(text))
        return "Enter the password you want to practice.";
      if (/[^\x20-\x7E]/.test(text))
        return "Use printable ASCII characters only (letters, numbers, symbols and spaces).";
      if (text.length > 128) return "Use 128 characters or fewer.";
      return null;
    },
    bytes(text) {
      return encoder.encode(text);
    }
  };

  // native/PasswordGenerator.swift — SecureRandom.index and shuffle.
  const generationFailure = "Could not generate a password with these settings.";
  const SecureRandom = {
    index(upper) {
      if (!Number.isInteger(upper) || upper < 1 || upper > 256)
        throw new Error(generationFailure);

      const limit = Math.floor(256 / upper) * upper;
      while (true) {
        let value;
        try {
          value = crypto.getRandomValues(new Uint8Array(1))[0];
        } catch {
          throw new Error("The secure random source is unavailable.");
        }
        if (value < limit) return value % upper;
      }
    },

    shuffle(array) {
      for (let i = array.length - 1; i > 0; i--) {
        const j = this.index(i + 1);
        [array[i], array[j]] = [array[j], array[i]];
      }
    }
  };

  // native/PasswordGenerator.swift — bounded constructive generation.
  const PasswordGenerator = {
    generate(policy) {
      const error = policy.validationMessage;
      if (error) throw new Error(error);

      const groups = policy.characterGroups;
      const alphabet = policy.alphabet;
      const result = [];
      const used = new Set();
      const orderedGroups = groups.slice();

      if (!groups.length || !alphabet.length)
        throw new Error("Choose at least one character type.");

      SecureRandom.shuffle(orderedGroups);
      for (const group of orderedGroups) {
        const candidates = policy.avoidRepeatedCharacters
          ? group.filter(b => !used.has(b)) : group;
        if (!candidates.length)
          throw new Error("Not enough unique characters for this length.");

        const byte = candidates[SecureRandom.index(candidates.length)];
        result.push(byte);
        used.add(byte);
      }

      const remaining = policy.length - result.length;
      if (policy.avoidRepeatedCharacters) {
        const pool = alphabet.filter(b => !used.has(b));
        if (pool.length < remaining)
          throw new Error("Not enough unique characters for this length.");
        for (let i = 0; i < remaining; i++) {
          const index = SecureRandom.index(pool.length);
          result.push(pool.splice(index, 1)[0]);
        }
        SecureRandom.shuffle(result);
      } else if (policy.avoidConsecutiveRepeats) {
        SecureRandom.shuffle(result);
        let last = result[result.length - 1];
        for (let i = 0; i < remaining; i++) {
          const choices = alphabet.filter(b => b !== last);
          if (!choices.length)
            throw new Error("Enable more characters to avoid repetition.");
          const byte = choices[SecureRandom.index(choices.length)];
          result.push(byte);
          last = byte;
        }
      } else {
        for (let i = 0; i < remaining; i++)
          result.push(alphabet[SecureRandom.index(alphabet.length)]);
        SecureRandom.shuffle(result);
      }

      const allowed = new Set(alphabet);
      if (result.length !== policy.length ||
          result.some(b => !allowed.has(b)) ||
          groups.some(g => !result.some(b => g.includes(b))) ||
          (policy.avoidRepeatedCharacters && new Set(result).size !== result.length) ||
          (policy.avoidConsecutiveRepeats &&
            result.some((b, i) => i > 0 && result[i - 1] === b)))
        throw new Error(generationFailure);

      const output = Uint8Array.from(result);
      result.fill(0);
      return output;
    },

    generateString(policy) {
      const output = this.generate(policy);
      const text = decode(output);
      output.fill(0);
      return text;
    }
  };

  // native/TrainingEngine.swift — TrainingOptions and effective overrides.
  class TrainingOptions {
    constructor(values = {}) {
      Object.assign(this, {
        resetOnMistake: true,
        allowBackspace: true,
        autoSubmit: false,
        hideAfterVisible: true,
        maskTyped: true,
        showMistakes: true,
        sound: false,
        haptics: true,
        autoForgetOnCompletion: true,
        strictMode: false,
        unlimitedPractice: false,
        askBeforeForgetting: false,
        confirmBeforeReplacing: true,
        keyboardOnly: false,
        hintStyle: 0
      }, values);
    }

    get effectiveResetOnMistake() {
      return this.strictMode || this.resetOnMistake;
    }
    get effectiveAllowBackspace() {
      return !this.strictMode && this.allowBackspace;
    }
    get effectiveAutoSubmit() {
      return this.autoSubmit;
    }
  }

  function customGoals(visible, memory) {
    return {
      visible: clamp(visible, 0, 50),
      memory: clamp(memory, 1, 100)
    };
  }

  // native/TrainingEngine.swift — the engine counts; the view owns the secret.
  class TrainingEngine {
    constructor(goals, options = new TrainingOptions()) {
      this.options = options;
      this.updateGoals(goals);
      this.start();
    }

    updateGoals(goals) {
      this.visibleGoal = Math.max(0, goals.visible);
      this.memoryGoal = Math.max(1, goals.memory);
      this.reconcileCompletion();
    }

    get totalGoal() { return this.visibleGoal + this.memoryGoal; }
    // Goal-credited repetitions; raw counters may exceed a lowered goal or
    // accumulate beyond the goal in unlimited practice.
    get totalEarned() {
      return Math.min(this.visibleCorrect, this.visibleGoal) +
        Math.min(this.memoryCorrect, this.memoryGoal);
    }
    get remaining() {
      return Math.max(0, this.visibleGoal - this.visibleCorrect) +
        Math.max(0, this.memoryGoal - this.memoryCorrect);
    }
    get hasReachedGoals() {
      return this.visibleCorrect >= this.visibleGoal &&
        this.memoryCorrect >= this.memoryGoal;
    }
    get progress() { return this.totalGoal > 0 ? Math.min(1, this.totalEarned / this.totalGoal) : 0; }
    get progressPercent() { return Math.round(this.progress * 100); }
    get accuracyPercent() {
      return this.totalAttempts ? Math.round(this.totalCorrect / this.totalAttempts * 100) : 100;
    }

    reconcileCompletion() {
      this.completed = this.hasReachedGoals && !this.options.unlimitedPractice;
      return this.completed;
    }

    start() {
      this.visibleCorrect = 0;
      this.memoryCorrect = 0;
      this.totalAttempts = 0;
      this.totalCorrect = 0;
      this.totalMistakes = 0;
      this.consecutiveCorrect = 0;
      this.bestConsecutiveCorrect = 0;
      this.hintPending = false;
      this.completed = false;
    }

    recordHint(passwordVisible) {
      if (passwordVisible) return;
      this.hintPending = true;
      if (this.options.effectiveResetOnMistake) {
        this.memoryCorrect = 0;
        this.consecutiveCorrect = 0;
      }
    }

    recordReveal(passwordVisible) {
      if (!passwordVisible) this.recordHint(false);
    }

    attempt(correct, passwordVisible) {
      this.totalAttempts++;
      const wasHinted = this.hintPending;
      this.hintPending = false;

      if (correct) {
        this.totalCorrect++;
        if (passwordVisible) {
          this.visibleCorrect = Math.min(this.visibleGoal, this.visibleCorrect + 1);
          this.consecutiveCorrect = 0;
        } else if (wasHinted) {
          if (this.options.effectiveResetOnMistake) {
            this.memoryCorrect = 0;
            this.consecutiveCorrect = 0;
          }
          return { kind: "hintedCorrect", completed: false };
        } else {
          if (this.memoryCorrect < this.memoryGoal) {
            this.memoryCorrect++;
          } else if (this.visibleCorrect < this.visibleGoal) {
            this.visibleCorrect++;
          } else {
            this.memoryCorrect++;
          }
          this.consecutiveCorrect++;
          this.bestConsecutiveCorrect = Math.max(
            this.bestConsecutiveCorrect, this.consecutiveCorrect
          );
        }

        const reached = this.visibleCorrect >= this.visibleGoal &&
          this.memoryCorrect >= this.memoryGoal;
        if (reached && !this.options.unlimitedPractice) {
          this.completed = true;
          return { kind: "correct", completed: true };
        }
        return { kind: "correct", completed: false };
      }

      this.totalMistakes++;
      this.consecutiveCorrect = 0;
      if (this.options.effectiveResetOnMistake) {
        if (passwordVisible) this.visibleCorrect = 0;
        else this.memoryCorrect = 0;
      }
      return { kind: "incorrect", completed: false };
    }
  }

  // Browser view state. No state is persisted between sessions.
  let policy = new PasswordPolicy();
  let options = new TrainingOptions();
  let difficulty = 0;
  let custom = { visible: 5, memory: 10 };
  let secret = new Uint8Array(0);
  let active = false;
  let visible = false;
  let hintedIndices = null;
  let completionVisible = false;
  let awaitingForget = false;
  let copied = false;
  let copying = false;
  let pendingReplacement = null;
  let revealTimer = null;
  let revealSerial = 0;
  let copyTimer = null;
  let copySerial = 0;
  let timedReveal = false;
  let lastAutoValue = false;
  let pageGone = false;

  const engine = new TrainingEngine({ visible: 2, memory: 3 }, options);
  const typing = $("typing");
  const ownDialog = $("own-dialog");
  const replaceDialog = $("replace-dialog");
  const cover = $("cover");

  const basicFields = {
    lowercase: "Lowercase letters (a–z)",
    uppercase: "Uppercase letters (A–Z)",
    digits: "Numbers (0–9)",
    symbols: "Special characters (!@#$…)",
    excludeAmbiguous: "Exclude ambiguous: 0 O o 1 l I |"
  };

  const advancedFields = {
    excludeSimilarSymbols: "Exclude similar symbols: ` ' \" ; : , . |",
    avoidRepeatedCharacters: "Avoid repeated characters",
    avoidConsecutiveRepeats: "Avoid consecutive identical characters",
    easyTyping: "Easy to type (turns off special characters)",
    numbersOnly: "Numbers only / PIN",
    useCustomSymbols: "Custom special characters"
  };

  const trainingFields = {
    hideAfterVisible: "Automatically hide password after visible repetitions",
    resetOnMistake: "Require consecutive correct memory attempts",
    allowBackspace: "Allow backspace",
    autoSubmit: "Automatically submit when finished typing",
    maskTyped: "Mask typed password",
    showMistakes: "Show mistakes",
    strictMode: "Strict mode (no backspace, paste, hints or reveal)",
    unlimitedPractice: "Unlimited practice (Finish erases password and progress)",
    autoForgetOnCompletion: "Automatically forget completed password",
    askBeforeForgetting: "Ask before forgetting completed password",
    confirmBeforeReplacing: "Confirm before replacing a practiced password"
  };

  function selectOptions(id, labels) {
    $(id).replaceChildren(...labels.map((label, index) => {
      const option = document.createElement("option");
      option.value = String(index);
      option.textContent = label;
      return option;
    }));
  }

  function createChecks(id, fields, onChange) {
    for (const [key, labelText] of Object.entries(fields)) {
      const label = document.createElement("label");
      label.className = "check";
      const checkbox = document.createElement("input");
      checkbox.type = "checkbox";
      checkbox.id = key;
      checkbox.addEventListener("change", () => onChange(key, checkbox.checked));
      label.append(checkbox, document.createTextNode(labelText));
      $(id).append(label);
    }
  }

  function setText(id, value) {
    $(id).textContent = String(value);
  }

  function feedback(message = "", kind = "") {
    setText("feedback", message);
    $("feedback").className = kind;
  }

  function focusTyping() {
    if (active && !cover.open && !ownDialog.open && !replaceDialog.open)
      typing.focus({ preventScroll: true });
  }

  function focusPractice() {
    if (!active) return;
    const rect = $("password-card").getBoundingClientRect();
    if (rect.top < 90 || rect.top > window.innerHeight - 140)
      $("password-card").scrollIntoView({ block: "start" });
    focusTyping();
  }

  function updatePolicy() {
    const error = policy.validationMessage;
    const bits = error ? 0 : policy.entropyBits;
    const level = error ? -1 : strengthIndex(bits);
    const color = error ? "" : StrengthLevel[level][1];

    setText("policy-error", error || "");
    setText("strength-title", error ? "—" : StrengthLevel[level][0]);
    $("strength-title").style.color = color;
    setText("strength-bits", error ? "" :
      policy.entropyIsUpperBound
        ? `≤ ${Math.round(bits)} bits · upper bound`
        : `${Math.round(bits)} bits`);

    [...$("strength-meter").children].forEach((segment, i) => {
      segment.style.background = i <= level ? color : "";
    });

    $("short-warning").hidden = policy.length >= 16;
    policy.useCustomSymbols = policy.symbolPreset === 5;
    $("symbol-preset").value = String(policy.symbolPreset);
    $("useCustomSymbols").checked = policy.useCustomSymbols;
    $("custom-symbol-box").hidden = !policy.useCustomSymbols;
    const symbolsUsable = policy.symbols && !policy.numbersOnly && !policy.easyTyping;
    $("symbol-preset").disabled = !symbolsUsable;
    $("useCustomSymbols").disabled = !symbolsUsable;
    $("custom-symbols").disabled = !symbolsUsable || !policy.useCustomSymbols;
    setText("symbol-preview", policy.activeSymbolSource);

    for (const button of document.querySelectorAll("[data-generate]"))
      button.disabled = Boolean(error);

    for (const key of ["lowercase", "uppercase", "digits", "symbols"])
      $(key).disabled = policy.numbersOnly || (key === "symbols" && policy.easyTyping);
  }

  function syncPolicy() {
    for (const key of Object.keys({ ...basicFields, ...advancedFields }))
      $(key).checked = policy[key];

    $("length").value = policy.length;
    $("range").value = policy.length;
    const preset = LengthPreset.findIndex(p => p[1] === policy.length);
    $("preset").value = String(preset < 0 ? 10 : preset);
    $("symbol-preset").value = String(policy.symbolPreset);
    $("custom-symbols").value = policy.customSymbols;
    $("excluded").value = policy.excludedCharacters;
    updatePolicy();
  }

  function setLength(value) {
    if (!Number.isFinite(value)) value = policy.length;
    policy.length = clamp(value, 6, 64);
    $("length").value = policy.length;
    $("range").value = policy.length;
    const index = LengthPreset.findIndex(p => p[1] === policy.length);
    $("preset").value = String(index < 0 ? 10 : index);
    updatePolicy();
  }

  function goals() {
    const [, v, m] = TrainingDifficulty[difficulty];
    return v === null ? { ...custom } : { visible: v, memory: m };
  }

  function syncTraining() {
    const current = goals();
    engine.options = options;
    engine.updateGoals(current);

    $("difficulty").value = String(difficulty);
    $("custom-goals").hidden = difficulty !== 5;
    $("visible-goal").value = custom.visible;
    $("memory-goal").value = custom.memory;
    setText("goal-summary", difficulty === 5
      ? `Total required correct repetitions: ${current.visible + current.memory}`
      : `Includes ${current.visible} correct while visible and ${current.memory} correct from memory (${current.visible + current.memory} total).`);

    for (const key of Object.keys(trainingFields))
      $(key).checked = options[key];

    $("allowBackspace").disabled = options.strictMode;
    $("resetOnMistake").disabled = options.strictMode;
    $("hint-style").disabled = options.strictMode;
    $("hint-style").value = String(options.hintStyle);

    if (active && current.visible === 0 && engine.totalEarned === 0) {
      stopReveal();
      visible = false;
    }
    if (options.strictMode) {
      hintedIndices = null;
      if (timedReveal) stopReveal();
      closeHintMenu();
    }
    if (active && !completionVisible && engine.remaining === 0 &&
        !options.unlimitedPractice) {
      engine.reconcileCompletion();
      showCompletion();
      return;
    }
    render();
  }

  function renderPassword() {
    const display = $("password");
    display.replaceChildren();
    if (!active) {
      display.textContent = "—";
      display.setAttribute("aria-label", "Password removed");
      return;
    }

    const grouping = Number($("grouping").value);
    const colorCode = $("colors").checked;
    display.classList.toggle("large", $("large").checked);
    display.classList.toggle("masked", !visible);
    display.setAttribute("aria-label", visible ? "Password, visible" : "Password, hidden");

    const fragment = document.createDocumentFragment();
    let group = fragment;
    for (let i = 0; i < secret.length; i++) {
      if (grouping && i % grouping === 0) {
        group = document.createElement("span");
        group.className = "pw-group";
        fragment.append(group);
      }

      if (!visible && !hintedIndices?.has(i)) {
        group.append(document.createTextNode("•"));
        continue;
      }

      const char = String.fromCharCode(secret[i]);
      if (colorCode || !visible) {
        const span = document.createElement("span");
        span.textContent = char;
        span.className = !colorCode ? "revealed" :
          /[A-Z]/.test(char) ? "upper" :
          /[a-z]/.test(char) ? "lower" :
          /[0-9]/.test(char) ? "number" : "symbol";
        group.append(span);
      } else {
        group.append(document.createTextNode(char));
      }
    }
    display.append(fragment);
  }

  function updateCounter() {
    setText("counter", `${typing.value.length} / ${secret.length} characters`);
  }

  function updateInputDisabled() {
    typing.disabled = !active || completionVisible ||
      ownDialog.open || replaceDialog.open || cover.open;
    $("check").disabled = typing.disabled;
  }

  function render() {
    $("password-card").hidden = !active;
    $("practice-card").hidden = !active;
    $("completion").hidden = !completionVisible;
    renderPassword();
    updateInputDisabled();

    if (!active) return;
    setText("password-length", `${secret.length} characters`);
    setText("visibility", visible ? "Hide" : "Reveal");
    $("visibility").disabled = !visible && options.strictMode;
    $("visibility").title = !visible && options.strictMode
      ? "Reveal is off in strict mode." : "";
    $("hint").disabled = visible || options.strictMode;
    if ($("hint").disabled) closeHintMenu();

    setText("phase", visible ? "TYPE IT AGAIN" : "FROM MEMORY");
    setText("reps", `${engine.totalEarned} / ${engine.totalGoal}`);

    const visibleDone = engine.visibleCorrect >= engine.visibleGoal;
    setText("instruction", !visible
      ? "Type your password from memory."
      : visibleDone && !timedReveal
        ? "Press Hide when you're ready to practice from memory."
        : "Type your password exactly as shown.");

    typing.type = options.maskTyped ? "password" : "text";
    updateCounter();
    setText("correct", engine.totalCorrect);
    setText("mistakes", engine.totalMistakes);
    setText("accuracy", `${engine.accuracyPercent}%`);
    setText("remaining", engine.remaining);
    setText("percent", `${engine.progressPercent}%`);
    $("progress").value = engine.progressPercent;
    $("finish").hidden = !options.unlimitedPractice;
    $("copy").disabled = copying;
  }

  function closeHintMenu() {
    $("hint-menu").hidden = true;
    $("hint").setAttribute("aria-expanded", "false");
  }

  function stopReveal() {
    revealSerial++;
    clearTimeout(revealTimer);
    revealTimer = null;
    if (timedReveal) visible = false;
    timedReveal = false;
  }

  function clearCopyUI() {
    copySerial++;
    clearTimeout(copyTimer);
    copyTimer = null;
    copying = false;
    setText("copy", "Copy password");
    setText("clipboard", "No copy made in this session.");
  }

  function clearInput() {
    typing.value = "";
    lastAutoValue = false;
    updateCounter();
  }

  function clearOwn() {
    $("own-value").value = "";
    setText("own-error", "");
    if (ownDialog.open) ownDialog.close();
  }

  function closeOverlays() {
    pendingReplacement = null;
    if (replaceDialog.open) replaceDialog.close();
    clearOwn();
    closeHintMenu();
  }

  // Best-effort browser cleanup; JS strings and the system clipboard
  // cannot be guaranteed to have been erased by a webpage.
  function scrub() {
    stopReveal();
    clearCopyUI();
    closeOverlays();
    secret.fill(0);
    secret = new Uint8Array(0);
    hintedIndices = null;
    visible = false;
    active = false;
    copied = false;
    completionVisible = false;
    awaitingForget = false;
    engine.start();
    clearInput();
    feedback();
    $("password").replaceChildren();
    setText("password-length", "");
    setText("final-stats", "");
    render();
  }

  function restart(hidden = false, focus = true) {
    if (!secret.length) return;
    stopReveal();
    closeOverlays();
    clearInput();
    feedback();
    hintedIndices = null;
    engine.options = options;
    engine.updateGoals(goals());
    engine.start();
    active = true;
    completionVisible = false;
    awaitingForget = false;
    visible = !hidden && engine.visibleGoal > 0;
    setText("final-stats", "");
    render();
    if (focus) focusPractice();
  }

  function installPassword(newSecret, focus = true) {
    scrub();
    secret = newSecret;
    restart(false, focus);
  }

  function performReplacement(kind, focus = true) {
    try {
      let next;
      if (kind === "own") {
        const value = $("own-value").value;
        const error = CustomPassword.validationMessage(value);
        if (error) {
          setText("own-error", error);
          return;
        }
        next = CustomPassword.bytes(value);
      } else {
        if (!policy.isValid) {
          updatePolicy();
          return;
        }
        next = PasswordGenerator.generate(policy);
      }
      installPassword(next, focus);
    } catch (error) {
      setText("policy-error", error.message);
      pendingReplacement = null;
      if (replaceDialog.open) replaceDialog.close();
      updateInputDisabled();
    }
  }

  function requestReplacement(kind) {
    if (kind === "generate" && !policy.isValid) return;

    if ((active || awaitingForget) && options.confirmBeforeReplacing &&
        (engine.totalAttempts > 0 || copied || copying || awaitingForget)) {
      pendingReplacement = kind;
      replaceDialog.showModal();
      updateInputDisabled();
      $("replace-no").focus();
      return;
    }
    performReplacement(kind);
  }

  function cancelReplacement() {
    const wasOwn = pendingReplacement === "own";
    pendingReplacement = null;
    if (replaceDialog.open) replaceDialog.close();
    if (wasOwn) clearOwn();
    updateInputDisabled();
    if (active) focusTyping();
    else if (completionVisible) $("completion-title").focus();
  }

  function finishCard(title, stats = "", ask = false) {
    if (ask) {
      stopReveal();
      clearInput();
      closeOverlays();
      clearCopyUI();
      hintedIndices = null;
      visible = false;
      active = false;
      feedback();
    } else {
      scrub();
    }

    completionVisible = true;
    awaitingForget = ask;
    setText("completion-title", title);
    setText("final-stats", stats);
    $("final-stats").hidden = !stats;
    $("removed").hidden = ask;
    $("ask").hidden = !ask;
    $("another").hidden = ask;
    render();
    $("completion-title").focus({ preventScroll: true });
    $("completion").scrollIntoView({ block: "nearest" });
  }

  function showCompletion() {
    const stats = `${plural(engine.totalCorrect, "correct repetition")}\n` +
      `${engine.accuracyPercent}% accuracy\n${plural(engine.totalMistakes, "mistake")}`;

    finishCard("You've got it.", stats,
      options.askBeforeForgetting || !options.autoForgetOnCompletion);
  }

  function manualForget() {
    finishCard("Password forgotten.");
  }

  function mistakeMessage(typed, target, show) {
    if (!show) return "Not quite. Try again.";
    const difference = typed.length - target.length;
    if (difference !== 0)
      return `Your password is ${plural(Math.abs(difference), "character")} too ${difference < 0 ? "short" : "long"}.`;

    for (let i = 0; i < target.length; i++)
      if (typed[i] !== target[i])
        return `Incorrect character at position ${i + 1}.`;

    return "Not quite. Try again.";
  }

  // native/main.swift — submitAttempt.
  function submit(auto = false) {
    if (!active || !secret.length || completionVisible || typing.disabled) return;

    if (timedReveal) {
      stopReveal();
      render();
    }

    if (visible && engine.visibleCorrect >= engine.visibleGoal) {
      feedback("Hide the password to continue from memory.", "warning");
      return;
    }

    const typed = typing.value;
    if (!typed) {
      if (!lastAutoValue) feedback("Type your password first.");
      focusTyping();
      return;
    }

    if (!auto && lastAutoValue) return;
    const target = decode(secret);
    const correct = typed === target;
    hintedIndices = null;
    closeHintMenu();
    const outcome = engine.attempt(correct, visible);

    if (outcome.completed) {
      showCompletion();
      return;
    }

    if (outcome.kind === "correct") {
      clearInput();
      let message;
      if (visible && engine.visibleCorrect >= engine.visibleGoal) {
        if (options.hideAfterVisible) {
          visible = false;
          message = "✓ Correct! Visible repetitions complete — now type it from memory.";
        } else {
          message = "✓ Correct! Press Hide when you're ready to practice from memory.";
        }
      } else if (visible) {
        message = "✓ Correct! Keep going.";
      } else if (options.unlimitedPractice && engine.remaining === 0) {
        message = "✓ Correct! Goal reached — press Finish when you're done.";
      } else {
        message = `✓ Correct! ${engine.remaining} remaining.`;
      }
      feedback(message, "success");
    } else if (outcome.kind === "hintedCorrect") {
      clearInput();
      feedback("Correct — but that attempt used a hint or reveal, so it doesn't count. Type it from memory.", "warning");
    } else {
      feedback(mistakeMessage(typed, target, options.showMistakes), "error");
      if (!options.effectiveAllowBackspace) clearInput();
    }

    lastAutoValue = auto;
    render();
    focusTyping();
  }

  function toggleVisibility() {
    if (!active) return;
    if (!visible && options.strictMode) {
      feedback("Reveal is off in strict mode.", "warning");
      return;
    }
    hintedIndices = null;
    closeHintMenu();

    if (timedReveal) {
      stopReveal();
    } else if (visible) {
      visible = false;
    } else {
      // Any user-requested hidden → visible transition is assistance.
      engine.recordReveal(false);
      visible = true;
    }
    feedback();
    render();
    focusTyping();
  }

  // native/main.swift — applyHint, with a serial-guarded timed reveal.
  function applyHint(style) {
    if (!active || visible || options.strictMode) return;
    stopReveal();
    engine.recordHint(false);
    options.hintStyle = style;
    $("hint-style").value = String(style);
    hintedIndices = new Set();
    const n = secret.length;

    if (style === 0 || style === 2) hintedIndices.add(0);
    if (style === 1 || style === 2) hintedIndices.add(n - 1);
    if (style === 3) {
      const size = Number($("grouping").value) || 4;
      for (let i = 0; i < n; i += size) hintedIndices.add(i);
    }

    if (style === 4 || style === 5) {
      hintedIndices = null;
      timedReveal = true;
      visible = true;
      const serial = ++revealSerial;
      revealTimer = setTimeout(() => {
        if (serial !== revealSerial || !active) return;
        stopReveal();
        render();
      }, style === 4 ? 2000 : 5000);
    }
    closeHintMenu();
    feedback("Hint used. The next memory attempt won't earn a repetition.", "warning");
    render();
    focusTyping();
  }

  async function copyPassword() {
    if (!active || copying) return;
    const serial = ++copySerial;
    clearTimeout(copyTimer);
    copying = true;
    $("copy").disabled = true;

    try {
      if (!navigator.clipboard?.writeText) throw new Error("Unavailable");
      await navigator.clipboard.writeText(decode(secret));
      if (serial !== copySerial || !active) return;

      copied = true;
      setText("copy", "✓ Copied");
      setText("clipboard", "Copied to your clipboard. This demo can't auto-clear it.");
      copyTimer = setTimeout(() => {
        if (serial === copySerial) setText("copy", "Copy password");
      }, 1600);
    } catch {
      if (serial !== copySerial || !active) return;
      setText("copy", "Copy password");
      setText("clipboard", "Couldn't copy automatically — reveal and select the password above to copy it.");
    } finally {
      if (serial === copySerial) {
        copying = false;
        $("copy").disabled = false;
      }
    }
  }

  // Generator controls never replace the current password by themselves.
  selectOptions("preset", LengthPreset.map(([name, len]) =>
    len ? `${name} — ${len}` : name));
  selectOptions("symbol-preset", SymbolPreset.map(p => p[0]));
  selectOptions("difficulty", TrainingDifficulty.map(p => p[0]));
  selectOptions("hint-style", HintStyle);

  for (let i = 0; i < 8; i++)
    $("strength-meter").append(document.createElement("i"));

  const policyChange = (key, value) => {
    if (key === "useCustomSymbols") {
      if (value) policy.symbolPreset = 5;
      else if (policy.symbolPreset === 5) policy.symbolPreset = 0;
      policy.useCustomSymbols = policy.symbolPreset === 5;
    } else {
      policy[key] = value;
    }
    updatePolicy();
  };

  createChecks("basic-options", basicFields, policyChange);
  createChecks("advanced-options", advancedFields, policyChange);

  createChecks("training-options", trainingFields, (key, value) => {
    options[key] = value;
    lastAutoValue = false;
    syncTraining();
  });

  $("preset").onchange = event => {
    const value = LengthPreset[Number(event.target.value)][1];
    if (value !== null) setLength(value);
  };
  $("range").oninput = event => setLength(Number(event.target.value));
  $("length").oninput = event => {
    const value = event.target.valueAsNumber;
    if (Number.isFinite(value) && value >= 6 && value <= 64) setLength(value);
  };
  $("length").onchange = event => setLength(event.target.valueAsNumber);
  $("minus").onclick = () => setLength(policy.length - 1);
  $("plus").onclick = () => setLength(policy.length + 1);

  $("symbol-preset").onchange = event => {
    policy.symbolPreset = Number(event.target.value);
    policy.useCustomSymbols = policy.symbolPreset === 5;
    updatePolicy();
  };
  $("custom-symbols").oninput = event => {
    policy.customSymbols = event.target.value;
    updatePolicy();
  };
  $("excluded").oninput = event => {
    policy.excludedCharacters = event.target.value;
    updatePolicy();
  };
  $("reset-generator").onclick = () => {
    policy = new PasswordPolicy();
    syncPolicy();
  };

  for (const button of document.querySelectorAll("[data-generate]"))
    button.onclick = () => requestReplacement("generate");

  $("difficulty").onchange = event => {
    difficulty = Number(event.target.value);
    syncTraining();
  };

  function readGoals() {
    const v = $("visible-goal").valueAsNumber;
    const m = $("memory-goal").valueAsNumber;
    custom = customGoals(
      Number.isFinite(v) ? v : custom.visible,
      Number.isFinite(m) ? m : custom.memory
    );
    syncTraining();
  }
  $("visible-goal").onchange = readGoals;
  $("memory-goal").onchange = readGoals;

  $("reset-training").onclick = () => {
    options = new TrainingOptions();
    difficulty = 2;
    custom = { visible: 5, memory: 10 };
    lastAutoValue = false;
    syncTraining();
  };

  $("hint-style").onchange = event => {
    options.hintStyle = Number(event.target.value);
  };

  for (const id of ["grouping", "colors", "large"])
    $(id).onchange = renderPassword;

  $("visibility").onclick = toggleVisibility;
  $("copy").onclick = copyPassword;
  $("restart").onclick = () => restart();
  $("forget").onclick = manualForget;
  $("finish").onclick = manualForget;
  $("check").onclick = () => submit();

  HintStyle.forEach((title, style) => {
    const button = document.createElement("button");
    button.type = "button";
    button.textContent = title;
    button.onclick = () => applyHint(style);
    $("hint-menu").append(button);
  });

  $("hint").onclick = () => {
    if ($("hint").disabled) return;
    const menu = $("hint-menu");
    menu.hidden = !menu.hidden;
    $("hint").setAttribute("aria-expanded", String(!menu.hidden));
    if (!menu.hidden) {
      [...menu.children].forEach((button, i) => {
        button.setAttribute("aria-pressed", String(i === options.hintStyle));
      });
      menu.children[options.hintStyle].focus({ preventScroll: true });
    }
  };

  document.addEventListener("keydown", event => {
    if (event.key === "Escape" && !$("hint-menu").hidden &&
        !ownDialog.open && !replaceDialog.open && !cover.open) {
      event.preventDefault();
      closeHintMenu();
      $("hint").focus();
    }
  });

  document.addEventListener("click", event => {
    if (!$("hint-menu").contains(event.target) && event.target !== $("hint"))
      closeHintMenu();
  });

  // TypingTextView equivalents. The own-password field intentionally allows paste.
  for (const eventName of ["paste", "drop", "dragover", "dragstart", "copy", "cut", "contextmenu"]) {
    typing.addEventListener(eventName, event => {
      event.preventDefault();
      if (eventName === "paste" || eventName === "drop")
        feedback("Pasting is not allowed in the typing field.", "warning");
    });
  }

  typing.addEventListener("beforeinput", event => {
    const type = event.inputType || "";
    if (/insertFromPaste|insertFromDrop|insertFromYank|insertReplacementText|historyUndo|historyRedo/.test(type)) {
      event.preventDefault();
      feedback("Pasting is not allowed in the typing field.", "warning");
    }
    if (!options.effectiveAllowBackspace && type.startsWith("delete")) {
      event.preventDefault();
      feedback("Backspace is off for this practice.", "warning");
    }
  });

  typing.addEventListener("keydown", event => {
    if (event.isComposing) return;
    if (event.key === "Enter") {
      event.preventDefault();
      if (!event.repeat) submit();
    } else if ((event.key === "Backspace" || event.key === "Delete") &&
               !options.effectiveAllowBackspace) {
      event.preventDefault();
      feedback("Backspace is off for this practice.", "warning");
    } else if (event.key === "Escape") {
      closeHintMenu();
    }
  });

  function inputChanged(event) {
    lastAutoValue = false;
    updateCounter();
    const inputType = event?.inputType || "";
    const deletion = inputType.startsWith("delete");
    if (!event?.isComposing && !deletion && active && options.effectiveAutoSubmit &&
        typing.value.length === secret.length) submit(true);
  }
  typing.addEventListener("input", inputChanged);
  typing.addEventListener("compositionend", event => {
    if (typing.value && !lastAutoValue) inputChanged(event);
  });

  $("own-open").onclick = () => {
    clearOwn();
    ownDialog.showModal();
    updateInputDisabled();
    $("own-value").focus();
  };

  function cancelOwn() {
    clearOwn();
    updateInputDisabled();
    if (active) focusTyping();
    else $("own-open").focus();
  }

  function ownStart() {
    const message = CustomPassword.validationMessage($("own-value").value);
    if (message) {
      setText("own-error", message);
      $("own-value").focus();
      return;
    }
    requestReplacement("own");
  }

  $("own-value").oninput = () => setText("own-error", "");
  $("own-value").onkeydown = event => {
    if (event.key === "Enter" && !event.isComposing) {
      event.preventDefault();
      ownStart();
    }
  };
  $("own-value").addEventListener("paste", event => {
    const text = event.clipboardData?.getData("text");
    if (text && /[\r\n]/.test(text)) {
      event.preventDefault();
      setText("own-error", "Use printable ASCII characters only (letters, numbers, symbols and spaces).");
    }
  });

  $("own-start").onclick = ownStart;
  $("own-cancel").onclick = cancelOwn;
  ownDialog.addEventListener("cancel", event => {
    event.preventDefault();
    cancelOwn();
  });

  $("replace-no").onclick = cancelReplacement;
  replaceDialog.addEventListener("cancel", event => {
    event.preventDefault();
    cancelReplacement();
  });
  $("replace-yes").onclick = () => {
    const kind = pendingReplacement;
    pendingReplacement = null;
    replaceDialog.close();
    if (kind) performReplacement(kind);
  };

  $("keep").onclick = () => restart(true);
  $("forget-completed").onclick = () => {
    const stats = $("final-stats").textContent;
    finishCard("You've got it.", stats);
  };

  // Privacy cover and page lifecycle.
  function showCover() {
    if (pageGone || cover.open) return;
    cover.showModal();
    updateInputDisabled();
  }
  function resume() {
    if (cover.open) cover.close();
    updateInputDisabled();
    if (replaceDialog.open) $("replace-no").focus();
    else if (ownDialog.open) $("own-value").focus();
    else if (active && $("demo-window").getBoundingClientRect().top < innerHeight &&
             $("demo-window").getBoundingClientRect().bottom > 0)
      focusTyping();
  }
  $("resume").onclick = resume;
  cover.addEventListener("cancel", event => {
    event.preventDefault();
    resume();
  });

  document.addEventListener("visibilitychange", () => {
    if (document.hidden) showCover();
  });

  window.addEventListener("pagehide", () => {
    pageGone = true;
    scrub();
    if (cover.open) cover.close();
    policy = new PasswordPolicy();
    options = new TrainingOptions();
    difficulty = 0;
    custom = { visible: 5, memory: 10 };
    $("colors").checked = false;
    $("large").checked = false;
    $("grouping").value = "0";
    syncPolicy();
    syncTraining();
  });

  window.addEventListener("pageshow", event => {
    if (event.persisted && pageGone) {
      pageGone = false;
      initialize();
    }
  });

  // Pure-logic self-tests. No secrets are logged, including on failure.
  window.__passdrillSelfTests = function () {
    const results = [];
    const test = (name, fn) => {
      try {
        const passed = Boolean(fn());
        results.push({ test: name, result: passed ? "PASS" : "FAIL" });
      } catch {
        results.push({ test: name, result: "FAIL" });
      }
    };
    const p = values => new PasswordPolicy(values);
    const quick = values => new TrainingEngine(
      { visible: 2, memory: 3 }, new TrainingOptions(values)
    );
    const level = x => StrengthLevel[strengthIndex(x.entropyBits)][0];
    const near = (a, b) => Math.abs(a - b) < 1e-9;
    const onlySymbols = { lowercase: false, uppercase: false, digits: false };
    const onlyLower = { uppercase: false, digits: false, symbols: false, length: 6 };

    test("Default category sizes", () =>
      p().characterGroups.map(g => g.length).join() === "24,24,8,15");
    test("Default alphabet is 71", () => p().alphabet.length === 71);
    test("Default strength", () =>
      Math.round(p().entropyBits) === 98 && level(p()) === "Very strong");
    test("Exact inclusion–exclusion", () => {
      const q = p();
      const n = 16;
      const count =
        71 ** n - 2 * 47 ** n - 63 ** n - 56 ** n +
        23 ** n + 2 * 39 ** n + 2 * 32 ** n + 48 ** n -
        15 ** n - 8 ** n - 2 * 24 ** n;
      return near(q.entropyBits, Math.log2(count));
    });
    test("Length eight: Fair, below unrestricted upper bound", () => {
      const q = p({ length: 8 });
      return level(q) === "Fair" && q.entropyBits < 8 * Math.log2(71);
    });
    test("Ambiguous disabled: 77, per Swift", () =>
      p({ excludeAmbiguous: false }).alphabet.length === 77);
    test("Lowercase 24: Very weak", () =>
      p(onlyLower).alphabet.length === 24 && level(p(onlyLower)) === "Very weak");
    test("Lowercase 26: Weak", () => {
      const q = p({ ...onlyLower, excludeAmbiguous: false });
      return q.alphabet.length === 26 && level(q) === "Weak";
    });
    test("Digits only", () => {
      const q = p({ numbersOnly: true, length: 6, excludeAmbiguous: false });
      return near(q.entropyBits, 6 * Math.log2(10)) && level(q) === "Very weak";
    });
    test("Strength boundaries", () =>
      [0, 28, 36, 50, 60, 80, 100, 130].every((n, i) => strengthIndex(n) === i));
    test("Avoidance upper bound", () => {
      const q = p({ avoidRepeatedCharacters: true });
      return q.entropyIsUpperBound && near(q.entropyBits, 16 * Math.log2(71));
    });

    const invalidCases = [
      [{ length: 5 }, "Choose a length between 6 and 64."],
      [{ length: 65 }, "Choose a length between 6 and 64."],
      [{ ...onlySymbols, symbols: false }, "Choose at least one character type."],
      [{ ...onlySymbols, easyTyping: true }, "Easy to type excludes special characters. Enable letters or numbers."],
      [{ numbersOnly: true, excludedCharacters: "0123456789" }, "Numbers are unavailable after exclusions. Review the excluded characters."],
      [{ ...onlySymbols, excludedCharacters: SymbolPreset[0][1] }, "An enabled character type has no characters left after exclusions."],
      [{ symbolPreset: 5, customSymbols: "" }, "Custom special characters are empty or entirely excluded."],
      [{ lowercase: true, uppercase: false, digits: false, symbols: true, symbolPreset: 5, customSymbols: "!@#", excludedCharacters: "abcdefghijklmnopqrstuvwxyz" }, "An enabled character type has no characters left after exclusions."],
      [{ symbolPreset: 5, customSymbols: "a!" }, "Custom special characters cannot include letters or numbers."],
      [{ symbolPreset: 5, customSymbols: " !" }, "Custom special characters cannot contain spaces or line breaks."],
      [{ symbolPreset: 5, customSymbols: "é!" }, "Custom special characters can only contain ASCII punctuation."],
      [{ numbersOnly: true, length: 20, avoidRepeatedCharacters: true }, "Not enough unique characters for this length. Disable repeated-character avoidance or add character types."],
      [{ numbersOnly: true, excludedCharacters: "012345678", avoidConsecutiveRepeats: true }, "Enable more characters to avoid repetition."]
    ];
    invalidCases.forEach(([values, expected], i) => {
      test(`Policy validation ${i + 1}`, () => p(values).validationMessage === expected);
    });

    test("Deduplicate punctuation", () =>
      p({ ...onlySymbols, symbolPreset: 5, customSymbols: "!!!@@@" }).alphabet.length === 2);
    test("SecureRandom.index(1)", () => SecureRandom.index(1) === 0);
    test("SecureRandom invalid bounds", () => [0, 257].every(n => {
      try { SecureRandom.index(n); return false; } catch { return true; }
    }));
    test("SecureRandom valid range", () =>
      Array.from({ length: 256 }, (_, i) => i + 1)
        .every(n => { const x = SecureRandom.index(n); return x >= 0 && x < n; }));

    const profiles = [
      ["All categories", {}],
      ["Lowercase", { uppercase: false, digits: false, symbols: false }],
      ["Uppercase", { lowercase: false, digits: false, symbols: false }],
      ["Numbers", { numbersOnly: true }],
      ["Symbols", onlySymbols],
      ["Unique", { avoidRepeatedCharacters: true }],
      ["No adjacent repeats", { avoidConsecutiveRepeats: true }],
      ["Explicit exclusions", { excludedCharacters: "abCD28!@" }]
    ];

    for (const [name, values] of profiles) {
      test(`${name}: 200 samples at each length 6–64`, () => {
        for (let length = 6; length <= 64; length++) {
          const q = p({ ...values, length });
          const groups = q.characterGroups;
          const allowed = new Set(q.alphabet);
          let first = null;
          let varied = false;

          for (let i = 0; i < 200; i++) {
            const result = PasswordGenerator.generate(q);
            const valid = result.length === length &&
              result.every(b => allowed.has(b)) &&
              groups.every(g => result.some(b => g.includes(b))) &&
              (!q.avoidRepeatedCharacters || new Set(result).size === length) &&
              (!q.avoidConsecutiveRepeats ||
                result.every((b, j) => j === 0 || result[j - 1] !== b));
            if (!valid) return false;
            if (!first) first = result.slice();
            else if (result.some((b, j) => first[j] !== b)) varied = true;
            result.fill(0);
          }
          first.fill(0);
          if (!varied) return false;
        }
        return true;
      });
    }

    const customMessage = text => CustomPassword.validationMessage(text);
    test("Reject empty and spaces", () => ["", "   "].every(t =>
      customMessage(t) === "Enter the password you want to practice."));
    test("Reject non-ASCII, newline, emoji", () => ["pässwörd", "😀", "\n"].every(t =>
      customMessage(t) === "Use printable ASCII characters only (letters, numbers, symbols and spaces)."));
    test("Own password maximum", () =>
      customMessage("a".repeat(129)) === "Use 128 characters or fewer." &&
      !customMessage("a".repeat(128)));
    test("Preserve spaces exactly", () =>
      decode(CustomPassword.bytes(" example  ")) === " example  ");

    test("Difficulty presets", () => TrainingDifficulty.slice(0, 5)
      .every(([, v, m], i) => v + m === [5, 10, 15, 25, 50][i]));
    test("Custom goal clamping", () =>
      customGoals(-5, 0).visible === 0 && customGoals(-5, 0).memory === 1 &&
      customGoals(70, 140).visible === 50 && customGoals(70, 140).memory === 100);
    test("Initial counters", () => {
      const e = quick();
      return e.totalEarned === 0 && e.remaining === 5 &&
        e.progressPercent === 0 && e.accuracyPercent === 100;
    });
    test("Initial mistake", () => {
      const e = quick();
      return e.attempt(false, true).kind === "incorrect" &&
        e.totalAttempts === 1 && e.totalMistakes === 1 &&
        e.totalCorrect === 0 && e.totalEarned === 0 && e.accuracyPercent === 0;
    });
    test("Quick completion", () => {
      const e = quick();
      for (let i = 0; i < 4; i++) {
        if (e.attempt(true, i < 2).completed) return false;
      }
      return e.attempt(true, false).completed && e.completed && e.totalEarned === 5;
    });
    test("Visible mistake resets visible only", () => {
      const e = quick();
      e.attempt(true, true); e.attempt(true, false); e.attempt(false, true);
      return e.visibleCorrect === 0 && e.memoryCorrect === 1;
    });
    test("Memory mistake resets memory only", () => {
      const e = quick();
      e.attempt(true, true); e.attempt(true, false); e.attempt(false, false);
      return e.visibleCorrect === 1 && e.memoryCorrect === 0;
    });
    test("Optional nonconsecutive memory", () => {
      const e = quick({ resetOnMistake: false });
      e.attempt(true, false); e.attempt(false, false);
      return e.memoryCorrect === 1;
    });
    test("Strict mode overrides", () => {
      const e = quick({ resetOnMistake: false, strictMode: true });
      e.attempt(true, false); e.attempt(false, false);
      return !e.options.effectiveAllowBackspace && e.memoryCorrect === 0;
    });
    test("Hint while visible is ignored", () => {
      const e = quick();
      e.recordHint(true);
      return !e.hintPending;
    });
    for (const method of ["recordHint", "recordReveal"]) {
      test(`${method}: assisted attempts do not earn repetitions`, () => {
        const e = quick();
        e.attempt(true, true);
        e.attempt(true, false);
        e[method](false);
        if (!e.hintPending || e.memoryCorrect !== 0) return false;
        const outcome = e.attempt(true, false);
        return outcome.kind === "hintedCorrect" && e.totalCorrect === 3 &&
          e.totalAttempts === 3 && e.totalEarned === 1 && !e.completed;
      });
    }
    test("Hints preserve memory when consecutive mode is off", () => {
      const e = quick({ resetOnMistake: false });
      e.attempt(true, false); e.recordHint(false); e.attempt(true, false);
      return e.memoryCorrect === 1 && e.totalCorrect === 2;
    });
    test("Early hiding fills memory first", () => {
      const e = quick();
      for (let i = 0; i < 3; i++) e.attempt(true, false);
      if (e.memoryCorrect !== 3 || e.visibleCorrect !== 0) return false;
      e.attempt(true, false);
      return e.visibleCorrect === 1 && e.attempt(true, false).completed;
    });
    test("Unlimited practice", () => {
      const e = quick({ unlimitedPractice: true });
      for (let i = 0; i < 12; i++) e.attempt(true, false);
      return !e.completed && e.remaining === 0 && e.progressPercent === 100;
    });
    test("Accuracy rounding", () => {
      const e = quick();
      e.attempt(true, true); e.attempt(true, true); e.attempt(false, false);
      return e.accuracyPercent === 67;
    });
    test("Restart clears counters and hints", () => {
      const e = quick();
      e.attempt(true, false); e.recordHint(false); e.start();
      return !e.hintPending && !e.completed && e.totalAttempts === 0 &&
        e.totalCorrect === 0 && e.totalMistakes === 0 && e.totalEarned === 0 &&
        e.bestConsecutiveCorrect === 0 && e.consecutiveCorrect === 0;
    });
    test("Goal changes preserve progress", () => {
      const e = quick();
      e.attempt(true, true);
      e.updateGoals({ visible: 5, memory: 10 });
      return e.totalEarned === 1 && e.remaining === 14;
    });
    test("Goal decrease credits at most each goal", () => {
      const e = new TrainingEngine({ visible: 5, memory: 10 });
      for (let i = 0; i < 5; i++) e.attempt(true, true);
      e.updateGoals({ visible: 2, memory: 3 });
      const first = e.totalEarned === 2 && e.remaining === 3 && e.progressPercent === 40;
      e.attempt(true, false);
      return first && e.totalEarned === 3 && e.remaining === 2 && e.progressPercent === 60;
    });
    test("Goal decrease reconciles completion", () => {
      const e = new TrainingEngine({ visible: 1, memory: 3 });
      e.attempt(true, true); e.attempt(true, false); e.attempt(true, false);
      e.updateGoals({ visible: 1, memory: 2 });
      return e.completed && e.remaining === 0 && e.progressPercent === 100;
    });
    test("Leaving unlimited practice reconciles completion", () => {
      const e = quick({ unlimitedPractice: true });
      for (let i = 0; i < 6; i++) e.attempt(true, false);
      const open = !e.completed && e.remaining === 0 && e.totalEarned === 5;
      e.options.unlimitedPractice = false;
      e.updateGoals({ visible: 2, memory: 3 });
      return open && e.completed && e.totalEarned === 5 && e.remaining === 0;
    });
    test("Mistake messages", () =>
      mistakeMessage("a", "abc", true) === "Your password is 2 characters too short." &&
      mistakeMessage("abcd", "abc", true) === "Your password is 1 character too long." &&
      mistakeMessage("axc", "abc", true) === "Incorrect character at position 2." &&
      mistakeMessage("axc", "abc", false) === "Not quite. Try again.");

    console.table(results);
    const passed = results.filter(x => x.result === "PASS").length;
    const summary = { passed, failed: results.length - passed, total: results.length };
    console.info("Passdrill self-tests", summary);
    return { ...summary, results };
  };

  function initialize() {
    syncPolicy();
    syncTraining();
    performReplacement("generate", false);

    // Separate generated preview, never a user's active or own password.
    try {
      const previewPolicy = new PasswordPolicy();
      setText("preview-pass", PasswordGenerator.generateString(previewPolicy));
      setText("preview-bits", `${Math.round(previewPolicy.entropyBits)} bits`);
    } catch {
      setText("preview-pass", "••••••••••••••••");
    }
  }

  initialize();

  if (new URLSearchParams(location.search).get("selftest") === "1") {
    const banner = $("test-banner");
    banner.hidden = false;
    banner.textContent = "Running Passdrill logic self-tests…";
    setTimeout(() => {
      const result = window.__passdrillSelfTests();
      banner.textContent = `${result.passed}/${result.total} logic checks passed · ${result.failed} failed`;
      banner.className = result.failed ? "error" : "success";
    }, 100);
  }
})();
