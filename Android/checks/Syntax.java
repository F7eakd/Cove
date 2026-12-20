import java.util.List;
import javax.tools.*;
import com.sun.source.util.JavacTask;

class Syntax {
    public static void main(String[] files) throws Exception {
        JavaCompiler compiler = ToolProvider.getSystemJavaCompiler();
        var diagnostics = new DiagnosticCollector<JavaFileObject>();
        try (var manager = compiler.getStandardFileManager(diagnostics,null,null)) {
            var task = (JavacTask)compiler.getTask(null,manager,diagnostics,List.of("--release","17"),null,manager.getJavaFileObjects(files));
            task.parse();
            for (var d : diagnostics.getDiagnostics())
                if (d.getKind()==Diagnostic.Kind.ERROR) throw new AssertionError(d);
        }
        System.out.println("Java syntax OK");
    }
}
