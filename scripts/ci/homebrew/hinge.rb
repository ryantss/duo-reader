class Hinge < Formula
  desc "Control the hinge angle of a foldable iPhone Simulator"
  homepage "https://github.com/artemnovichkov/hinge"
  url "https://github.com/artemnovichkov/hinge/archive/refs/tags/v0.3.1.tar.gz"
  sha256 "102595db7fdf3099dee9a9244f4e62db8e4ec3f2390040b6547d428d0775e875"
  license "MIT"

  depends_on :macos

  def install
    libexec.install Dir["skills/hinge/scripts/*"]
    bin.install_symlink libexec/"hinge"
  end

  def caveats
    <<~EOS
      hinge requires Xcode with a foldable iOS Simulator runtime (e.g. iPhone Duo).
      The first run compiles a small helper and caches it in ~/.cache/hinge.
    EOS
  end

  test do
    assert_equal version.to_s, shell_output("#{bin}/hinge --version").strip
  end
end
