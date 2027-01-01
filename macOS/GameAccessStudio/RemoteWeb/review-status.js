'use strict';
(function(root){
 function presentIssues(items){
  const raw=Array.isArray(items)?items.map(String).map(v=>v.trim()).filter(Boolean):[];
  const meaningful=raw.filter(v=>!/^[-=_*\s]+$/.test(v)&&!/^VERIFY (?:FAILED|SUCCEEDED)\b/i.test(v)&&! /^(?:server_warning|code|iris-code|NSUnderlyingError)\s*:/i.test(v));
  const result=[],seen=new Set();
  for(const original of meaningful.length?meaningful:raw){
   const text=original.replace(/^(?:description|NSLocalizedDescription)\s*:\s*/i,'');
   const key=text.replace(/\s+\((?:ITMS-)?\d{4,6}\)(?:\s+n\/a)?(?:\s+\(ID:[^)]+\))?\s*$/i,'').replace(/\s+/g,' ').toLocaleLowerCase();
   if(!seen.has(key)){seen.add(key);result.push(text);}
  }
  return result;
 }
 function describe(r={}){
  if(!r.id)return null;
  const v=r.verification||{},d=r.deliveryReport||{};
  const verifyErrors=Array.isArray(v.errors)?v.errors:[],uploadErrors=Array.isArray(d.errors)?d.errors:[];
  const upload=['delivering','delivery_attention','delivery_requested'].includes(r.state);
  const errors=upload?uploadErrors:verifyErrors;
  const text=(errors.join('\n')+'\n'+(r.message||'')).trim();
  const value={stage:upload?'Upload':'Verify',tone:'neutral',title:'IPA đã sẵn sàng để Verify',summary:'Chưa gửi IPA. Kiểm tra thông tin rồi xác nhận Verify.',action:'',errors,warnings:upload?(d.warnings||[]):(v.warnings||[]),legacy:false,context:d.context||[],exitCode:d.exitCode};
  if(upload){
   if(r.state==='delivering')return {...value,tone:'pending',title:'Đang Upload',summary:'Mac đang gửi đúng IPA đã được bạn xác nhận. Chờ kết quả, không gửi thêm yêu cầu.'};
   if(r.state==='delivery_requested'&&value.warnings.some(w=>/eTags cannot be empty/i.test(w)))return {...value,tone:'warning',title:'CLI báo Upload hoàn tất · Có cảnh báo eTags',summary:'Công cụ Apple kết thúc lượt upload không có error và ghi cảnh báo eTags. Chưa xác nhận build đã xử lý xong trên TestFlight.',action:'Kiểm tra đúng Version/Build trên App Store Connect. Không upload lại chỉ vì cảnh báo này.'};
   if(r.state==='delivery_requested')return {...value,tone:value.warnings.length?'warning':'success',title:d.appleStatus?'Apple đã tiếp nhận IPA · '+d.appleStatus:'Upload hoàn tất theo kết quả CLI',summary:'Apple còn xử lý build. Đây chưa phải xác nhận build đã sẵn sàng trên TestFlight.',action:'Xem kết quả xử lý trong App Store Connect. Không tự upload lại.'};
   value.tone='error';value.title='Upload gặp lỗi · Chưa xác nhận hoàn tất';
   value.summary=/client configuration failed/i.test(text)?'Transporter CLI không khởi tạo được cấu hình. Chưa đủ thông tin để xác định nguyên nhân cụ thể.':(presentIssues(uploadErrors)[0]||'Lần gửi trước gặp lỗi hoặc bị gián đoạn; chưa có xác nhận upload hoàn tất.');
   value.action='Kiểm tra build trên App Store Connect trước khi thử gửi lại. GameAccess đang chặn gửi lặp.';
   value.legacy=!uploadErrors.length;
   if(value.legacy)value.errors=r.message?[r.message]:['Chưa có chi tiết lỗi được lưu cho lần gửi trước.'];
   return value;
  }
  if(r.state==='verifying')return {...value,tone:'pending',title:'Apple đang Verify IPA',summary:'Đang kiểm tra gói với Apple. Chưa chạy Upload.'};
  if(['verify_failed','verify_attention'].includes(r.state)){
   value.tone='error';value.title=r.state==='verify_attention'?'Verify bị gián đoạn':'Verify không thành công';
   value.summary=presentIssues(verifyErrors)[0]||r.message||'Chưa nhận được kết quả Verify hợp lệ.';
   value.action='Khắc phục lỗi rồi Verify lại. Upload đang bị chặn.';
   const previous=text.match(/previously uploaded version:\s*['‘“"]?([0-9]+(?:\.[0-9]+)*)/i)||text.match(/previousBundleVersion\s*:\s*([0-9]+(?:\.[0-9]+)*)/i);
   if(previous&&/bundle version must be higher/i.test(text)){
    const old=previous[1],next=/^[0-9]{1,15}$/.test(old)?String(BigInt(old)+1n):'';
    value.title='Build quá thấp hoặc đã được sử dụng';
    value.summary='IPA hiện tại có Build '+r.build+'. Apple đã nhận Build '+old+' và yêu cầu số Build lớn hơn.';
    value.action='Chọn Update của chính game này, đặt Build '+(next?'từ '+next:'lớn hơn '+old)+', ký lại rồi Verify. Giữ nguyên Game ID và key.';
   }else if(/auth error|authentication|1235|incorrect password/i.test(text)){
    value.title='Apple chưa chấp nhận kết nối';value.summary='Không xác thực được kết nối Apple nên chưa kiểm tra được nội dung IPA.';value.action='Kiểm tra Apple ID và app-specific password trong Cài đặt, lưu lại rồi Verify. Upload đang bị chặn.';
   }else if(/90426|SwiftSupport folder is missing|Invalid Swift Support/i.test(text)){
    value.title='IPA thiếu hoặc sai SwiftSupport';value.action='Xuất lại IPA bằng bộ công cụ phù hợp, sau đó Update cùng game, ký và Verify lại. Upload đang bị chặn.';
   }
   return value;
  }
  if(r.state==='verified')return {...value,tone:value.warnings.length?'warning':'success',title:value.warnings.length?'Verify thành công · Có cảnh báo':'Verify thành công · Chưa Upload',summary:'Bước kiểm tra IPA đã qua. Upload chưa được thực hiện.',action:value.warnings.length?'Có thể Upload sau khi bạn đọc và chấp nhận cảnh báo trong hộp xác nhận.':'Chỉ Upload sau khi bạn xác nhận riêng.'};
  return value;
 }
 const api={describe,presentIssues};if(typeof module!=='undefined'&&module.exports)module.exports=api;root.GameAccessReviewStatus=api;
})(typeof globalThis!=='undefined'?globalThis:this);
