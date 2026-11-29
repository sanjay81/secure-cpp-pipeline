from conan import ConanFile
from conan.tools.cmake import cmake_layout

class SecureApp(ConanFile):
    name = "secureapp"
    version = "0.1.0"
    settings = "os", "compiler", "build_type", "arch"
    generators = "CMakeDeps", "CMakeToolchain"
    
    def requirements(self):
        self.requires("fmt/10.2.1")
        
    def build_requirements(self):
        self.test_requires("gtest/1.14.0")
        
    def layout(self):
        cmake_layout(self)