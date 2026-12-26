// This is a partial file write - only the end section
// Lines 744-759
    
    ImGui::End();
    
    // Render ImGui draw data using OpenGL ES 2.0 renderer
    ImGui_ImplOpenGLES2_RenderDrawLists(ImGui::GetDrawData());
}
- (void)addLog:(NSString *)line color:(UIColor *)color {
    if (!line) return;
    [self.log addObject:line];
    // Original also renders colored log lines in UI.
    NSLog(@"[TFTModUI] %@", line);
}