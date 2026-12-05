{
  inputs,
  lib,
  pkgs,
  aiModule,
}:
let
  fixtureInputs = inputs // {
    estus = ./_skills-fixtures/estus;
    intel-performance-skills = ./_skills-fixtures/intel;
    low-level-dev-skills = ./_skills-fixtures/lowlevel;
    rewrite-rs-skills = ./_skills-fixtures/rewrite;
    trailofbits-skills = ./_skills-fixtures/trailofbits;
    asd-ste100-skill = ./_skills-fixtures/ste100;
  };
  fixturePolicy = {
    lowlevel = [
      "build-systems/cmake"
      "low-level-programming/cpp-coroutines"
      "profilers/strace-ltrace"
    ];
    rewrite = [ "skills/misc/rust-ffi" ];
    trailofbits = [ "plugins/testing-handbook-skills/skills/cargo-fuzz" ];
    ste100 = [
      "SKILL.md"
      "LICENSE"
      "references"
    ];
  };
  skills = import ./_skills.nix {
    inputs = fixtureInputs;
    inherit lib pkgs;
    sourcePolicy = fixturePolicy;
  };
  duplicateSkills = import ./_skills.nix {
    inputs = fixtureInputs // {
      intel-performance-skills = ./_skills-fixtures/duplicates;
    };
    inherit lib pkgs;
    sourcePolicy = fixturePolicy;
  };
  replacement = ./_skills-fixtures/extra/cpp-coroutines;
  missingSkills = import ./_skills.nix {
    inputs = fixtureInputs;
    inherit lib pkgs;
    sourcePolicy = fixturePolicy // {
      rewrite = [ "skills/misc/missing" ];
    };
  };
  names = args: builtins.attrNames (skills.resolve args);
  fails = value: !(builtins.tryEval (builtins.deepSeq value true)).success;
  require = label: condition: if condition then true else throw "agent-skills check failed: ${label}";
  missingRootEntry = import ./_skills.nix {
    inputs = fixtureInputs;
    inherit lib pkgs;
    sourcePolicy = fixturePolicy // {
      ste100 = [
        "SKILL.md"
        "examples"
      ];
    };
  };

  # Evaluate the actual public module, including its normal list/path merge types.
  home =
    modules:
    inputs.home-manager.lib.homeManagerConfiguration {
      inherit pkgs;
      extraSpecialArgs.hostFacts = { };
      modules = [
        inputs.oh-my-pi.homeManagerModules.default
        aiModule
        {
          home.username = "skills-check";
          home.homeDirectory = "/build/skills-check";
          home.stateVersion = "25.05";
          home.packages = lib.mkForce [ ];
          modules.ai.omp = {
            enable = false;
            package = pkgs.hello;
          };
          modules.ai.mcp = {
            enable = false;
          };
        }
      ]
      ++ modules;
    };
  layered = home [ { modules.ai.skills.select = [ "-lowlevel/cmake" ]; } ];
  cleared = home [ { modules.ai.skills.select = lib.mkForce [ ]; } ];
  defaultHome = home [ ];
  estusHome = home [ { programs.estus.enable = true; } ];
  conflictingExtras = home [
    { modules.ai.skills.extra."external/cpp-coroutines" = replacement; }
    { modules.ai.skills.extra."external/cpp-coroutines" = ./_skills-fixtures/intel/skills/fixture; }
  ];
  forcedExtra = home [
    { modules.ai.skills.extra."external/cpp-coroutines" = ./_skills-fixtures/intel/skills/fixture; }
    { modules.ai.skills.extra."external/cpp-coroutines" = lib.mkForce replacement; }
  ];
  checks = [
    (require "helper selection is opt-in" (names { } == [ ]))
    (require "estus skills are discovered under their own namespace" (
      names { select = [ "estus/*" ]; } == [ "estus/estus-sre" ]
    ))
    (require "missing reviewed skill fails rather than shrinking defaults" (
      fails (builtins.attrNames missingSkills.catalog)
    ))
    (require "replacement sources expose reviewed entries only" (
      names {
        select = [
          "rewrite/*"
          "trailofbits/*"
        ];
      } == [
        "rewrite/rust-ffi"
        "trailofbits/cargo-fuzz"
      ]
    ))
    (require "repository-root skill takes its fixed ID, not the source basename" (
      names { select = [ "ste100/*" ]; } == [ "ste100/asd-ste100" ]
    ))
    (require "missing reviewed root-skill entry fails rather than shrinking the skill" (
      fails (builtins.attrNames missingRootEntry.catalog)
    ))
    (require "replacement excludes obsolete lowlevel FFI selector" (
      fails (names {
        select = [ "lowlevel/rust-ffi" ];
      })
    ))
    (require "unselected basename collisions coexist" (
      names { select = [ "intel/*" ]; } == [ "intel/fixture" ]
    ))
    (require "selected basename collision fails" (
      fails (names {
        select = [ "intel/*" ];
        extra."external/fixture" = replacement;
      })
    ))
    (require "exclusion removes collisions before validation" (
      names {
        select = [
          "-external/*"
          "intel/*"
        ];
        extra."external/fixture" = replacement;
      } == [ "intel/fixture" ]
    ))
    (require "exclusions win regardless of order" (
      names {
        select = [
          "lowlevel/*"
          "-lowlevel/cmake"
        ];
      } == names {
        select = [
          "-lowlevel/cmake"
          "lowlevel/*"
        ];
      }
    ))
    (require "partial component wildcard matches" (
      names {
        select = [ "int*/fix*" ];
      } == [ "intel/fixture" ]
    ))
    (require "exclusions also remove automatically included extras" (
      names {
        extra."external/cpp-coroutines" = replacement;
        select = [ "-external/*" ];
      } == [ ]
    ))
    (require "unknown positive fails even beside valid selection" (
      fails (names {
        select = [
          "builtin/*"
          "intel/missing"
        ];
      })
    ))
    (require "unmatched negative is nonfatal" (
      names {
        select = [
          "intel/*"
          "-external/missing"
        ];
      } == [ "intel/fixture" ]
    ))
    (require "invalid extra traversal fails" (
      fails (names {
        extra."external/../escape" = replacement;
      })
    ))
    (require "invalid wildcard fails" (
      fails (names {
        select = [ "intel/**" ];
      })
    ))
    (require "duplicate discovered ID fails even when unselected" (
      fails (builtins.attrNames (duplicateSkills.resolve { }))
    ))
    (require "curated inventory excludes unreviewed sibling skills" (
      names { select = [ "lowlevel/*" ]; } == [
        "lowlevel/cmake"
        "lowlevel/cpp-coroutines"
        "lowlevel/strace-ltrace"
      ]
    ))
    (require "conflicting ordinary extra definitions fail" (
      fails conflictingExtras.config.modules.ai.skills.extra
    ))
    (require "mkForce replaces conflicting extra definition" (
      forcedExtra.config.modules.ai.skills.extra."external/cpp-coroutines" == replacement
    ))
    (require "skillsSource cannot be independently assigned" (
      fails (home [ { modules.ai.skillsSource = replacement; } ]).config.modules.ai.skillsSource
    ))
  ];
  assembled = skills.build {
    select = [
      "estus/*"
      "intel/*"
      "lowlevel/cmake"
      "rewrite/*"
      "trailofbits/*"
      "ste100/*"
    ];
  };
  replaced = skills.build { extra."lowlevel/cpp-coroutines" = replacement; };
  excludedExtra = skills.build {
    select = [ "-lowlevel/*" ];
    extra."lowlevel/cpp-coroutines" = replacement;
  };
  invalidBuilders = lib.genAttrs [ "mismatch" "malformed" "missing" ] (
    name:
    let
      invalid = skills.build { extra."external/${name}" = ./_skills-fixtures/invalid + "/${name}"; };
    in
    pkgs.writeShellScript "reject-invalid-skill-${name}" ''
      set -euo pipefail
      ${invalid.buildCommand}
    ''
  );
in
assert lib.all (check: check) checks;
pkgs.runCommand "agent-skills-checks" { } ''
  ${pkgs.python3}/bin/python - <<'PY'
  import json
  import os
  from pathlib import Path
  import subprocess
  import tempfile

  assembled = Path("${assembled}")
  assert sorted(path.name for path in assembled.iterdir()) == ["asd-ste100", "cargo-fuzz", "cmake", "estus-sre", "fixture", "rust-ffi"]
  ste100 = assembled / "asd-ste100"
  assert sorted(path.name for path in ste100.iterdir()) == ["LICENSE", "SKILL.md", "references"]
  assert (ste100 / "references/rules.md").read_text() == "retained reference\n"
  assert (ste100 / "LICENSE").read_bytes() == Path("${./_skills-fixtures/ste100/LICENSE}").read_bytes()
  fixture = assembled / "fixture"
  assert (fixture / "references/note.txt").read_text() == "retained reference\n"
  assert os.access(fixture / "scripts/probe", os.X_OK)
  assert (fixture / ".upstream-license/COPYRIGHT.md").read_bytes() == Path(
      "${./_skills-fixtures/intel/COPYRIGHT.md}"
  ).read_bytes()
  for notice in ["LICENSE", "NOTICE"]:
      assert (assembled / "cmake/.upstream-license" / notice).read_bytes() == (
          Path("${./_skills-fixtures/lowlevel}") / notice
      ).read_bytes()

  for skill, source in [
      ("estus-sre", "${./_skills-fixtures/estus}"),
      ("rust-ffi", "${./_skills-fixtures/rewrite}"),
      ("cargo-fuzz", "${./_skills-fixtures/trailofbits}"),
  ]:
      assert (assembled / skill / ".upstream-license/LICENSE").read_bytes() == (
          Path(source) / "LICENSE"
      ).read_bytes()
  replaced = Path("${replaced}") / "cpp-coroutines"
  assert (replaced / "references/replacement.txt").read_text() == "only replacement reference\n"
  assert not (replaced / "bundled-only.txt").exists()
  assert not (replaced / ".upstream-license").exists()
  assert list(Path("${excludedExtra}").iterdir()) == []

  # These are assembled public module outputs, not copies of option defaults.
  baseline = sorted(path.name for path in Path("${defaultHome.config.modules.ai.skillsSource}").iterdir())
  layered = sorted(path.name for path in Path("${layered.config.modules.ai.skillsSource}").iterdir())
  assert "cmake" in baseline
  assert "estus-sre" not in baseline
  assert layered == [name for name in baseline if name != "cmake"]
  assert list(Path("${cleared.config.modules.ai.skillsSource}").iterdir()) == []
  # Enabling Estus selects its skill alongside the unchanged defaults.
  with_estus = sorted(path.name for path in Path("${estusHome.config.modules.ai.skillsSource}").iterdir())
  assert with_estus == sorted(baseline + ["estus-sre"])

  builders = json.loads(${builtins.toJSON (builtins.toJSON invalidBuilders)})
  with tempfile.TemporaryDirectory() as temporary:
      for name, builder in builders.items():
          result = subprocess.run(
              [builder],
              env={**os.environ, "out": str(Path(temporary) / name)},
              capture_output=True,
              text=True,
              check=False,
          )
          assert result.returncode != 0, f"invalid skill {name} was accepted"
  PY
  touch "$out"
''
